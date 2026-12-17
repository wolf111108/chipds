// Passive monitor for sim_tb_top (1 ps / 100 fs). Outside the DUT SAIF scope.
// Order, LSB first: DQ[63:0], DQS_P[7:0], DQS_N[7:0], DM[7:0].
wire [87:0] io_pad = {ddr3_dm_fpga, ddr3_dqs_n_fpga, ddr3_dqs_p_fpga, ddr3_dq_fpga};
wire [87:0] io_tristate;
`include "ddr_taps.svh"
wire [63:0] io_rd_dq;
wire [7:0] io_rd_dqs;
for (genvar io_g=0; io_g<8; io_g++) begin: io_chip
    wire enabled = mem_rnk[0].gen_mem[io_g].u_comp_ddr3.out_en;
    assign io_rd_dq[io_g*8+:8] = mem_rnk[0].gen_mem[io_g].u_comp_ddr3.dq_out_en_dly & {8{enabled}};
    assign io_rd_dqs[io_g] = mem_rnk[0].gen_mem[io_g].u_comp_ddr3.dqs_out_en_dly[0] & enabled;
end
wire [87:0] io_rd = {8'b0, io_rd_dqs, io_rd_dqs, io_rd_dq};
`ifdef BLOCK_DDR_STATS
`include "ddr_online.svh"
`else
integer io_file = 0;
task automatic io_sample(input [7:0] marker);
    $fdisplay(io_file,"%c %0d %b %b %b",marker,longint'($realtime*10.0),io_pad,io_tristate,io_rd);
endtask
task automatic io_begin;
    io_file=$fopen("ddr.events","w");
    if (!io_file) $fatal(1,"cannot open DDR event trace");
    io_sample("B");
endtask
always @(io_pad or io_tristate or io_rd) if (io_file!=0) io_sample("E");
task automatic io_end;
    io_sample("F");
    $fclose(io_file);
    io_file=0;
endtask
`endif
