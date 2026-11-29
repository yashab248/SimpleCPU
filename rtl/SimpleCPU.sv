module SimpleCPU (
	input  logic [9:0] SW,
	input  logic [1:0] KEY,
	output logic [9:0] LEDR,
	output logic [6:0] HEX5, HEX4, HEX3, HEX2, HEX1, HEX0
);

	logic wA, Imm, clk, reset;
	
	logic [1:0] rA, rB, aluOp, selR;
	
	assign wA = SW[9];
	assign rA = SW[8:7];
	assign rB = SW[6:5];
	assign aluOp = SW[4:3];
	
	assign Imm = SW[2];
	assign selR = SW[1:0];
	
	assign clk = KEY[1];
	assign reset = ~KEY[0];
	
	
	logic [7:0] dataA, dataB, aluR, memR, result, outReg, sum, diff;
	
	
	//register file module
	regfile rf (
		.clk(clk), .reset(reset), .wA(wA),
		.writeNum(rA), .selA(rA), .selB(rB),
		.dataW(result), .dataA(dataA), .dataB(dataB)
	);
	
	assign sum  = dataA + dataB;
	assign diff = dataA - dataB;
	always_comb begin
		case (aluOp)
			2'b00: aluR = sum;
			2'b01: aluR = diff;
			2'b10: aluR = dataA * dataB;
			2'b11: aluR = dataA & dataB;
		endcase
	end
	
	//condition codes
	logic C, Bor, Vp, Vm, N, Z;
	assign C   = (dataA[7] & dataB[7])  | (dataA[7] & ~sum[7])  | (dataB[7] & ~sum[7]);
	assign Bor = (~dataA[7] & dataB[7]) | (dataB[7] & diff[7])  | (~dataA[7] & diff[7]);
	assign Vp  = (~dataA[7] & ~dataB[7] & sum[7])  | (dataA[7] & dataB[7] & ~sum[7]);
	assign Vm  = (dataA[7] & ~dataB[7] & ~diff[7]) | (~dataA[7] & dataB[7] & diff[7]);
	assign N   = aluR[7];
	assign Z   = (aluR == 8'b0);
	assign LEDR = {4'b0000, Z, N, Vm, Vp, Bor, C};
	
	
	
	logic memWE, ioWE;
	assign ioWE  = ~wA &  dataB[7];   // address >= 128 -> OutReg
	assign memWE = ~wA & ~dataB[7];   // address <  128 -> Memory
	
	logic [7:0] mem [0:127];
	always_ff @(posedge clk) begin
		if (memWE) mem[dataB[6:0]] <= dataA;
	end
	assign memR = mem[dataB[6:0]];
	
	always_ff @(posedge clk or posedge reset) begin
		if (reset)     outReg <= 8'd0;
		else if (ioWE) outReg <= dataA;
	end
	
	
	always_comb begin
		case (selR)
			2'b00: result = memR;
			2'b01: result = aluR;
			2'b10: result = dataB;
			2'b11: result = Imm ? 8'hFF : 8'h01;   // -1 or +1
		endcase
	end
	
	
	sevenseg d5 (dataA[7:4],  HEX5);
	sevenseg d4 (dataA[3:0],  HEX4);
	sevenseg d3 (outReg[7:4], HEX3);
	sevenseg d2 (outReg[3:0], HEX2);
	sevenseg d1 (result[7:4], HEX1);
	sevenseg d0 (result[3:0], HEX0);


endmodule