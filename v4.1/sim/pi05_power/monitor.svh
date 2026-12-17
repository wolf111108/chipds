// Included at the end of the generated sim_tb_top (time unit 1 ps).
wire ck = dut.clk;
wire issued = dut.system_i.core.u_frontend.issue_valid_reg.Q;
integer wb, ab, yb, expected_issues, cycles=0, issues=0, reads=0, writes=0;
integer rq=0, wq=0, pending_b=0, i0, j0, off, l, col0, fd, last_r=0, last_w=0;
integer indexq [0:99999];
reg read_last [0:99999];
reg [159:0] desc;
reg [511:0] lines [0:99999], gold [0:8191];
reg [31:0] addr;
reg [63:0] lane;
reg [7:0] checksum;
reg counting=0;
string saif;

task automatic send_byte(input [7:0] b);
    integer j;
    reg [9:0] frame;
    begin
        frame={1'b1,b,1'b0};
        for(j=0;j<10;j=j+1) begin
            uart_in=frame[j];
            repeat(200) @(negedge ck);
        end
    end
endtask

always @(posedge ck) if(counting) begin
    cycles=cycles+1;
    if (issued) issues=issues+1;
    if (dut.error || dut.led_error || !dut.calibrated) $fatal(1,"DUT error or calibration lost");
    if (dut.arvalid && dut.arready) begin
        if (dut.araddr[5:0]!==0 || dut.arlen>=64 ||
            dut.araddr[11:6]+int'(dut.arlen)>=64) $fatal(1,"bad AR");
        off=dut.araddr>=desc[63:32] ? wb+((dut.araddr-desc[63:32])>>6) :
                                        ((dut.araddr-desc[31:0])>>6);
        if(off<0 || off+dut.arlen>=wb+ab || rq+dut.arlen>=wb+ab) $fatal(1,"AR range");
        for(j0=0;j0<=dut.arlen;j0=j0+1) begin
            indexq[rq+j0]=off+j0;
            read_last[rq+j0]=j0==dut.arlen;
        end
        rq=rq+dut.arlen+1;
    end
    if (dut.awvalid && dut.awready) begin
        if(dut.awaddr!==desc[95:64]+wq*64 || dut.awlen>=64 ||
           dut.awaddr[11:6]+int'(dut.awlen)>=64) $fatal(1,"bad AW");
        wq=wq+dut.awlen+1;
        pending_b=pending_b+1;
    end
    if (dut.bvalid && dut.bready) begin
        if (dut.bresp!==0 || dut.bid!==0) $fatal(1,"B response");
        pending_b=pending_b-1;
    end
    if (dut.rvalid && dut.rready) begin
        if (reads>=rq || dut.rresp!==0 || dut.rid!==0 || dut.rlast!==read_last[reads] ||
            dut.rdata!==lines[indexq[reads]]) $fatal(1,"R beat %0d",reads);
        reads=reads+1;
    end
    if (dut.wvalid && dut.wready) begin
        if (writes>=yb || dut.wdata!==gold[writes]) $fatal(1,"W beat %0d",writes);
        if (dut.wlast!==((writes%64==63)||(writes==yb-1))) $fatal(1,"WLAST beat %0d",writes);
        writes=writes+1;
    end
    if (cycles%1000==0) begin
        $fdisplay(fd,"%0d,1000,%0d,%0d",cycles,reads-last_r,writes-last_w);
        last_r=reads; last_w=writes;
    end
end

initial begin
    #20000000000;
    $fatal(1,"timeout calibrated=%b ready=%b error=%b cycles=%0d",dut.calibrated,dut.led_ready,dut.led_error,cycles);
end

initial begin
    if (!$value$plusargs("desc=%h",desc) || !$value$plusargs("wb=%d",wb) ||
        !$value$plusargs("ab=%d",ab) || !$value$plusargs("yb=%d",yb) ||
        !$value$plusargs("issues=%d",expected_issues) || !$value$plusargs("saif=%s",saif)) $fatal(1,"missing args");
    $readmemh("input.mem",lines,0,wb+ab-1);
    $readmemh("gold.mem",gold,0,yb-1);
    fd=$fopen("axi_windows.csv","w");
    $fdisplay(fd,"end_cycle,cycles,read_beats,write_beats");
    $set_gate_level_monitoring("on");
    $set_toggle_region(sim_tb_top.dut);
    wait(dut.calibrated===1'b1);
    repeat(64) @(negedge ck);
    if (dut.led_ready!==1) $fatal(1,"not ready after calibration");
    $display("CALIBRATED %t",$time);
    for(i0=0;i0<wb+ab;i0=i0+1) begin
        addr=i0<wb ? desc[31:0]+64*i0 : desc[63:32]+64*(i0-wb);
        for(l=0;l<8;l=l+1) begin
            for(col0=0;col0<8;col0=col0+1) lane[col0*8+:8]=lines[i0][64*col0+8*l+:8];
            case(l)
                // DDR_write
            endcase
        end
    end
    fork
        begin
            checksum=0;
            send_byte(8'ha5);
            for(i0=0;i0<20;i0=i0+1) begin
                send_byte(desc[8*i0+:8]);
                checksum=checksum^desc[8*i0+:8];
            end
            send_byte(checksum);
        end
        begin
            while ({dut.cmd_valid,dut.cmd_ready} !== 2'b11) begin
                @(negedge ck);
                if (dut.led_error) $fatal(1,"UART rejected");
            end
            $display("BEGIN %t",$time);
            $toggle_start();
            counting=1;
            while (dut.done!==1'b1) @(negedge ck);
            counting=0;
            $toggle_stop();
            $display("END %t cycles=%0d issues=%0d R=%0d W=%0d",$time,cycles,issues,reads,writes);
        end
    join
    if (cycles%1000) $fdisplay(fd,"%0d,%0d,%0d,%0d",cycles,cycles%1000,reads-last_r,writes-last_w);
    $fclose(fd);
    if (pending_b!=0 || rq!=wb+ab || reads!=rq || wq!=yb || writes!=yb || issues!=expected_issues)
        $fatal(1,"incomplete job");
    // Allow the PHY to drain before reading back the model. Exclude this from SAIF.
    repeat(1024) @(negedge ck);
    if (dut.led_done!==1 || dut.led_error!==0) $fatal(1,"bad completion");
    for(i0=0;i0<yb;i0=i0+1) begin
        addr=desc[95:64]+64*i0;
        for(l=0;l<8;l=l+1) begin
            case(l)
                // DDR_read
            endcase
            for(col0=0;col0<8;col0=col0+1)
                if (lane[col0*8+:8]!==gold[i0][64*col0+8*l+:8]) $fatal(1,"DDR writeback beat %0d",i0);
        end
    end
    $toggle_report(saif,1.0e-9,sim_tb_top.dut);
    $display("V41_MIX_PASS %0d %0d %0d %0d",cycles,issues,reads,writes);
    $finish;
end
endmodule
