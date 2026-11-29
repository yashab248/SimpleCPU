#!/usr/bin/env python3
"""
SimpleCPU assembler and reference model.

Turns assembly into the SW[9:0] switch settings you flip on the board, and can
optionally execute the program on a cycle-accurate software model of the RTL.

    python3 tools/encode.py programs/warmup.asm          # switch table
    python3 tools/encode.py programs/warmup.asm --run    # + execute, show state
    python3 tools/encode.py programs/warmup.asm --md     # markdown table

Syntax (one instruction per line, ';' starts a comment):

    ADD   R1, R2        ; R1 <= R1 + R2        (also SUB, MUL, AND)
    MOV   R0, R1        ; R0 <= R1
    MOV   R0, #1        ; R0 <= +1             (immediate is only +1 or -1)
    MOV   R0, #-1       ; R0 <= -1 (0xFF)
    LOAD  R0, [R1]      ; R0 <= Mem[R1]
    STORE R0, [R1]      ; Mem[R1] <= R0        (OutReg if R1 >= 128)

SW layout:  SW[9]=wA  SW[8:7]=rA  SW[6:5]=rB  SW[4:3]=aluOp  SW[2]=Imm  SW[1:0]=selR
"""
import argparse
import re
import sys

ALU_OPS = {"ADD": 0b00, "SUB": 0b01, "MUL": 0b10, "AND": 0b11}
SEL_MEM, SEL_ALU, SEL_MOV, SEL_IMM = 0b00, 0b01, 0b10, 0b11


class AsmError(Exception):
    pass


def parse_reg(tok):
    m = re.fullmatch(r"R([0-3])", tok.strip().upper())
    if not m:
        raise AsmError(f"bad register '{tok}' (expected R0..R3)")
    return int(m.group(1))


def parse_mem(tok):
    m = re.fullmatch(r"\[\s*(R[0-3])\s*\]", tok.strip(), re.I)
    if not m:
        raise AsmError(f"bad memory operand '{tok}' (expected [R0]..[R3])")
    return parse_reg(m.group(1))


def encode(line):
    """Return dict of control fields for one instruction."""
    parts = line.strip().split(None, 1)
    op = parts[0].upper()
    ops = [o.strip() for o in parts[1].split(",")] if len(parts) > 1 else []
    if len(ops) != 2:
        raise AsmError(f"'{op}' needs exactly 2 operands")
    a, b = ops

    f = dict(wA=0, rA=0, rB=0, aluOp=0, imm=0, selR=0)
    if op in ALU_OPS:
        f.update(wA=1, rA=parse_reg(a), rB=parse_reg(b), aluOp=ALU_OPS[op], selR=SEL_ALU)
    elif op == "MOV":
        f.update(wA=1, rA=parse_reg(a))
        if b.startswith("#"):
            val = int(b[1:], 0)
            if val not in (1, -1):
                raise AsmError("MOV immediate must be #1 or #-1")
            f.update(selR=SEL_IMM, imm=1 if val == -1 else 0)
        else:
            f.update(selR=SEL_MOV, rB=parse_reg(b))
    elif op == "LOAD":
        f.update(wA=1, rA=parse_reg(a), rB=parse_mem(b), selR=SEL_MEM)
    elif op == "STORE":
        f.update(wA=0, rA=parse_reg(a), rB=parse_mem(b))
    else:
        raise AsmError(f"unknown mnemonic '{op}'")
    return f


def sw_value(f):
    return (f["wA"] << 9) | (f["rA"] << 7) | (f["rB"] << 5) | (f["aluOp"] << 3) | (f["imm"] << 2) | f["selR"]


def load_program(path):
    prog = []
    with open(path) as fh:
        for n, raw in enumerate(fh, 1):
            text = raw.split(";")[0].strip()
            if not text:
                continue
            try:
                prog.append((text, encode(text)))
            except AsmError as e:
                sys.exit(f"{path}:{n}: {e}")
    return prog


class Model:
    """Software mirror of rtl/SimpleCPU.sv (one call to step() == one KEY[1] press)."""

    def __init__(self):
        self.R = [0] * 4
        self.mem = [0] * 128
        self.out = 0
        self.leds = dict(C=0, B=0, Vp=0, Vm=0, N=0, Z=0)
        self.result = 0

    def _comb(self, f):
        a, b = self.R[f["rA"]], self.R[f["rB"]]
        s, d = (a + b) & 0xFF, (a - b) & 0xFF
        alu = {0: s, 1: d, 2: (a * b) & 0xFF, 3: a & b}[f["aluOp"]]
        a7, b7, s7, d7 = a >> 7, b >> 7, s >> 7, d >> 7
        self.leds = dict(
            C=(a7 & b7) | (a7 & (1 - s7)) | (b7 & (1 - s7)),
            B=((1 - a7) & b7) | (b7 & d7) | ((1 - a7) & d7),
            Vp=((1 - a7) & (1 - b7) & s7) | (a7 & b7 & (1 - s7)),
            Vm=(a7 & (1 - b7) & (1 - d7)) | ((1 - a7) & b7 & d7),
            N=alu >> 7,
            Z=int(alu == 0),
        )
        sel = f["selR"]
        if sel == SEL_MEM:
            res = self.mem[b & 0x7F]
        elif sel == SEL_ALU:
            res = alu
        elif sel == SEL_MOV:
            res = b
        else:
            res = 0xFF if f["imm"] else 0x01
        self.result = res
        return a, b, res

    def peek(self, f):
        """Combinational view (what the LEDs/HEX show before the clock edge)."""
        self._comb(f)

    def step(self, f):
        a, b, res = self._comb(f)
        if f["wA"]:
            self.R[f["rA"]] = res
        elif b & 0x80:
            self.out = a
        else:
            self.mem[b & 0x7F] = a


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("program")
    ap.add_argument("--run", action="store_true", help="execute on the reference model")
    ap.add_argument("--md", action="store_true", help="emit a markdown table")
    args = ap.parse_args()

    prog = load_program(args.program)
    m = Model()

    if args.md:
        print("| # | wA | rA | rB | aluOp | Imm | selR | SW[9:0] | Instruction |")
        print("|--:|:--:|:--:|:--:|:-----:|:---:|:----:|:-------:|:------------|")
    else:
        print(f"{'#':>3}  wA rA rB aluOp Imm selR  SW[9:0]       Instruction")

    for i, (text, f) in enumerate(prog, 1):
        sw = format(sw_value(f), "010b")
        cols = (f["wA"], format(f["rA"], "02b"), format(f["rB"], "02b"),
                format(f["aluOp"], "02b"), f["imm"], format(f["selR"], "02b"))
        if args.md:
            print(f"| {i} | " + " | ".join(str(c) for c in cols) + f" | `{sw}` | `{text}` |")
        else:
            print(f"{i:>3}   {cols[0]}  {cols[1]} {cols[2]}   {cols[3]}    {cols[4]}   {cols[5]}   {sw}   {text}")
        if args.run:
            m.step(f)

    if args.run:
        print()
        print("Final state:  " + "  ".join(f"R{i}={v}" for i, v in enumerate(m.R)) + f"  OutReg={m.out}  Mem[0..7]={m.mem[:8]}")


if __name__ == "__main__":
    main()
