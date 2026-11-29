module regfile (
	input logic clk, reset, wA,
	input logic[1:0] writeNum, selA, selB, //which register to write on
	input logic[7:0] dataW, //value to write
	output logic[7:0] dataA, dataB //values being read
);


	logic [7:0] R0, R1, R2, R3; //4 registers
	logic[3:0] en;
	
	always_comb begin
		en = 4'b0000; //default no register is enabled
		if (wA) en[writeNum] = 1'b1; //enable is on
	end
	
	always_ff @(posedge clk or posedge reset) begin
		if (reset) begin
			R0 <= 8'b0;
			R1 <= 8'b0;
			R2 <= 8'b0;
			R3 <= 8'b0;
		end
		
		else begin 
			if (en[0]) R0 <= dataW;
			if (en[1]) R1 <= dataW;
			if (en[2]) R2 <= dataW;
			if (en[3]) R3 <= dataW;
		end
	end
	
	always_comb begin
		case (selA)
			2'd0: dataA = R0; //if 0 copy R0 into dataA
			2'd1: dataA = R1; //same things for everything here
			2'd2: dataA = R2;
			2'd3: dataA = R3;
		endcase

		case (selB)
			2'd0: dataB = R0;
			2'd1: dataB = R1;
			2'd2: dataB = R2;
			2'd3: dataB = R3;
		endcase
	end

endmodule