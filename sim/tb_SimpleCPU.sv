`timescale 1ns/1ps
// Self-checking testbench for SimpleCPU.
// Run (Icarus):   iverilog -g2012 -o sim.out rtl/*.sv sim/tb_SimpleCPU.sv && vvp sim.out
// Run (Questa):   vlog rtl/*.sv sim/tb_SimpleCPU.sv && vsim -c tb_SimpleCPU -do "run -all; quit"
module tb_SimpleCPU;

	logic [9:0] SW;
	logic [1:0] KEY;
	logic [9:0] LEDR;
	logic [6:0] HEX5, HEX4, HEX3, HEX2, HEX1, HEX0;

	SimpleCPU dut (.*);

	int errors = 0;

	// SW layout: {wA, rA, rB, aluOp, Imm, selR}
	localparam [1:0] MEM = 2'b00, ALU = 2'b01, MOVR = 2'b10, IMM = 2'b11;
	localparam [1:0] ADD = 2'b00, SUB = 2'b01, MUL = 2'b10, AND_ = 2'b11;

	task automatic drive(input logic w, input logic [1:0] ra, rb, op, input logic imm, input logic [1:0] sel);
		SW = {w, ra, rb, op, imm, sel};
		#2;
	endtask

	// KEY[1] is the clock: the register captures on the rising edge (button release).
	task automatic clk();
		KEY[1] = 1'b0; #5;
		KEY[1] = 1'b1; #5;
	endtask

	task automatic instr(input logic w, input logic [1:0] ra, rb, op, input logic imm, input logic [1:0] sel);
		drive(w, ra, rb, op, imm, sel);
		clk();
	endtask

	task automatic check(input string what, input logic [31:0] got, expected);
		if (got !== expected) begin
			$display("FAIL: %-28s got 0x%0h, expected 0x%0h", what, got, expected);
			errors++;
		end else
			$display("PASS: %-28s = 0x%0h", what, got);
	endtask

	initial begin
		KEY = 2'b11; SW = '0; #10;

		// ---- reset ----
		KEY[0] = 1'b0; #5; KEY[0] = 1'b1; #5;
		check("R0 after reset", dut.rf.R0, 0);
		check("R3 after reset", dut.rf.R3, 0);
		check("OutReg after reset", dut.outReg, 0);

		// ---- warm-up: R0..R3 = 1,2,3,4 ----
		instr(1, 2'd0, 2'd0, ADD, 0, IMM);    // MOV R0,#1
		instr(1, 2'd1, 2'd0, ADD, 0, IMM);    // MOV R1,#1
		instr(1, 2'd1, 2'd1, ADD, 0, ALU);    // ADD R1,R1
		instr(1, 2'd2, 2'd0, ADD, 0, IMM);    // MOV R2,#1
		instr(1, 2'd2, 2'd1, ADD, 0, ALU);    // ADD R2,R1
		instr(1, 2'd3, 2'd0, ADD, 0, IMM);    // MOV R3,#1
		instr(1, 2'd3, 2'd2, ADD, 0, ALU);    // ADD R3,R2
		check("R0 = 1", dut.rf.R0, 1);
		check("R1 = 2", dut.rf.R1, 2);
		check("R2 = 3", dut.rf.R2, 3);
		check("R3 = 4", dut.rf.R3, 4);

		// ---- 1+2+3+4 ----
		instr(1, 2'd0, 2'd1, ADD, 0, ALU);    // ADD R0,R1
		instr(1, 2'd0, 2'd2, ADD, 0, ALU);    // ADD R0,R2
		instr(1, 2'd0, 2'd3, ADD, 0, ALU);    // ADD R0,R3
		check("R0 = 1+2+3+4", dut.rf.R0, 10);

		// ---- output register via memory-mapped I/O ----
		instr(1, 2'd3, 2'd0, ADD, 1, IMM);    // MOV R3,#-1  (0xFF)
		check("R3 = 0xFF", dut.rf.R3, 8'hFF);
		instr(0, 2'd0, 2'd3, ADD, 0, MEM);    // STORE R0,[R3]
		check("OutReg = 10", dut.outReg, 10);
		check("HEX2 shows 'A'", HEX2, 7'b0001000);

		// ---- ALU ops + condition codes (checked BEFORE the clock edge) ----
		drive(1, 2'd0, 2'd1, MUL, 0, ALU);    // MUL R0,R1 : 10*2
		check("MUL result bus", dut.result, 20);
		clk();
		check("R0 = 20", dut.rf.R0, 20);

		drive(1, 2'd0, 2'd2, AND_, 0, ALU);   // AND R0,R2 : 20 & 3 = 0
		check("AND result bus", dut.result, 0);
		check("AND flags (Z only)", LEDR[5:0], 6'b100000);
		clk();

		drive(1, 2'd1, 2'd2, SUB, 0, ALU);    // SUB R1,R2 : 2-3 = 0xFF
		check("SUB flags (N,B)", LEDR[5:0], 6'b010010);
		clk();
		check("R1 = 0xFF", dut.rf.R1, 8'hFF);

		// ---- memory STORE / LOAD ----
		instr(1, 2'd3, 2'd0, ADD, 0, IMM);    // MOV R3,#1
		instr(0, 2'd2, 2'd3, ADD, 0, MEM);    // STORE R2,[R3] : Mem[1] = 3
		check("Mem[1] = 3", dut.mem[1], 3);
		check("OutReg untouched", dut.outReg, 10);
		instr(1, 2'd0, 2'd3, ADD, 0, MEM);    // LOAD R0,[R3]
		check("R0 = Mem[1]", dut.rf.R0, 3);

		// ---- reset clears regs/OutReg but not memory ----
		KEY[0] = 1'b0; #5; KEY[0] = 1'b1; #5;
		check("R0 after 2nd reset", dut.rf.R0, 0);
		check("OutReg after 2nd reset", dut.outReg, 0);
		check("Mem[1] survives reset", dut.mem[1], 3);

		$display("\n%s (%0d error%s)", errors == 0 ? "ALL TESTS PASSED" : "TESTS FAILED", errors, errors == 1 ? "" : "s");
		$finish;
	end

endmodule
