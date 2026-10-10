module sram_combo_1024x128(
	input clk,
	input rst_n,
	input wr_en,
	input [9:0] wr_addr ,   
	input [128-1:0] wr_data ,
	input rd_en,
	input [9:0] rd_addr ,

	output [128-1:0] Q
	);
	
	reg  	[9:0] addr;       
	wire    [128-1:0] data;         
    reg         CEB;     
	reg         WEB;     
	wire  	    BIST;    
	wire      	CEBM;   	
	wire        WEBM;     

	wire [9:0] AM;
	wire [127:0] DM;

	assign AM = 10'd0;
	assign DM = 128'd0;

    always@(*) begin
        if(wr_en)
            addr = wr_addr; 
        else if(rd_en)
            addr = rd_addr;
        else
            addr = 10'd0;
    end

    assign data = wr_data;

    always@(*) begin
        CEB = ~(wr_en|rd_en);
        WEB = ~wr_en;
    end

    assign BIST = 1'b0;
    assign CEBM = 1'b0;
    assign WEBM = 1'b0;

	wire [128-1:0] Q_out;
	TS1N28HPCUHDHVTB1024X128M4SB Weight_SRAM_0(
        .CLK(clk), 
		.CEB(CEB), 
		.WEB(WEB),
        .A(addr), 
		.D(data),
		.AM(AM),
		.DM(DM),
        .CEBM(CEBM),
		.WEBM(WEBM),
		.BIST(BIST),
		.RTSEL(2'b00),
		.WTSEL(2'b00),
        .Q(Q_out)
	);
	
	reg rd_en_d1;
	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			rd_en_d1 <= 1'd0;
		end
		else begin
			rd_en_d1 <= rd_en;
		end
	end

	assign Q = (rd_en_d1) ? Q_out: 128'd0;
endmodule
