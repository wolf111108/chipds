module rst_sync(
    input clk,
    input rst_n,
    output rst_n_x
);

reg [2:0] sync_rst_n_r ;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)
        sync_rst_n_r <= 3'd0;
    else 
        sync_rst_n_r <= {sync_rst_n_r[1:0], 1'd1} ;
end

assign rst_n_x = sync_rst_n_r[2];

endmodule


