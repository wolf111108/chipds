module sram_combo_512x128(
	input clk,
	input rst_n,
	input wr_en,
	input [8:0] wr_addr ,   
	input [128-1:0] wr_data ,
	input rd_en,
	input [8:0] rd_addr ,

	output [128-1:0] Q
	);
	
	reg  	[8:0] addr;       
	wire    [128-1:0] data;         
    reg         CEB;     
	reg         WEB;     
	wire  	    BIST;    
	wire      	CEBM;   	
	wire        WEBM;     

	wire [8:0] AM;
	wire [127:0] DM;

	assign AM = 9'd0;
	assign DM = 128'd0;

    always@(*) begin
        if(wr_en)
            addr = wr_addr; 
        else if(rd_en)
            addr = rd_addr;
        else
            addr = 9'd0;
    end

    assign data = wr_data;

    always@(*) begin
        CEB = ~(wr_en|rd_en);
        WEB = ~wr_en;
    end

    assign BIST = 1'b0;
    assign CEBM = 1'b0;
    assign WEBM = 1'b0;

	TS1N28HPCUHDHVTB512X128M4SB Input_SRAM_0(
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
        .Q(Q)
	);
	



endmodule
