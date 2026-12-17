integer wb,ab,hb,hit,pb,expected_issues,cycles,issues,reads,rq,windows,iar,wtr,htr;
integer jobs,fd,segfd,idx,op,seg,begin_cycle,ia_cycles,off,j,burst,ai,k;
integer indexq[0:49999];
reg lastq[0:49999];
reg [159:0] desc;
reg [511:0] lines[0:49999];
reg [1279:0] expect_data;
reg [10:0] expect_addr;
reg [7:0] checksum;
reg counting=0, ia_phase;
wire is_ia=(sched==3 || sched==4);
wire [31:0] wbase=desc[31:0], abase=desc[63:32], hint=desc[95:64];
wire [31:0] ar=dut.araddr;
wire pack=dut.system_i.reorder.pack_we;
task automatic preload(input [31:0] addr,input [511:0] word);
 integer l,c;
 reg [63:0] lane;
 begin
    for(l=0;l<8;l=l+1) begin
       for(c=0;c<8;c=c+1) lane[c*8+:8]=word[c*64+l*8+:8];
       case(l)
        // DDR_WRITE
       endcase
    end
 end
endtask
always @(posedge ck) if (counting) begin
 cycles++;
 if ($isunknown({issued,pack,dut.arvalid,dut.rvalid,sched,dut.error,dut.done}) || dut.error || dut.led_error || !dut.calibrated)
   $fatal(1,"unknown control/error at %d",cycles);
 if (issued) issues++;
 if (is_ia) begin
    ia_cycles++;
    if (issued || pack) $fatal(1,"IA overlap");
 end
 if (dut.awvalid!==0 || dut.wvalid!==0) $fatal(1,"DDR output write");
 if (dut.arvalid && dut.arready) begin
    burst=int'(dut.arlen)+1;
    if ($isunknown({ar,dut.arlen}) || ar[5:0]!=0 || ar[11:6]+burst>64) $fatal(1,"AR boundary");
    if (is_ia && ar==abase+64*iar && iar+burst<=ab) begin
       off=wb+iar; iar+=burst;
    end else if (!is_ia && ar==wbase+64*(wtr+hit*2048) && wtr+hit*2048+burst<=wb) begin
       off=wtr+hit*2048; wtr+=burst;
    end else if (!is_ia && ar==hint+64*htr && htr+burst<=hb) begin
       off=wb+ab+htr; htr+=burst;
    end else $fatal(1,"unexpected AR %h phase=%b cycle=%d",ar,is_ia,cycles);
    for(j=0;j<burst;j=j+1) begin
       indexq[rq+j]=off+j;
       lastq[rq+j]=j==burst-1;
    end
    rq+=burst;
 end
 if (dut.rvalid && dut.rready) begin
    if (reads>=rq || dut.rresp!==0 || dut.rid!==0 || dut.rlast!==lastq[reads] ||
        dut.rdata!==lines[indexq[reads]]) $fatal(1,"R beat %d",reads);
    reads++;
 end
 if (pack) begin
    if ($fscanf(fd,"%d %h",expect_addr,expect_data)!=2 ||
        dut.system_i.reorder.pack_addr!==expect_addr || dut.system_i.reorder.pack_data!==expect_data ||
        dut.system_i.ia_we!==0)
        $fatal(1,"window %d addr=%d expected=%d",windows,dut.system_i.reorder.pack_addr,expect_addr);
    windows++;
 end
 if (cycles%10000==0) begin
   $display("PROGRESS %s cycles=%d issued=%d reads=%d windows=%d",name,cycles,issues,reads,windows);
   $fflush();
 end
end
task automatic start_segment;
 begin
   begin_cycle=cycles;
   ia_phase=is_ia;
   $toggle_reset();
   $toggle_start();
 end
endtask
task automatic stop_segment;
 begin
   $toggle_stop();
   saif=$sformatf("%s.%0d.saif",name,seg);
   $toggle_report(saif,1.0e-9,sim_tb_top.dut);
   $fdisplay(segfd,"%s %d %d %d %d",name,seg,ia_phase,begin_cycle,cycles);
   $fflush(segfd);
   seg++;
 end
endtask
initial begin
 #20000000000;
 $fatal(1,"simulation timeout");
end
initial begin
 jobs=$fopen("commands.txt","r");
 segfd=$fopen("segments.txt","w");
 $set_gate_level_monitoring("on");
 $set_toggle_region(sim_tb_top.dut);
 wait(dut.calibrated===1);
 repeat(64) @(negedge ck);
 $display("CALIBRATED %t",$time);
 $fflush();
 op=0;
 while ($fscanf(jobs,"%s %h %d %d %d %d %d %d",name,desc,wb,ab,hb,hit,pb,expected_issues)==8) begin
    if(dut.led_ready!==1) $fatal(1,"not ready");
    $readmemh($sformatf("%s.input",name),lines,0,wb+ab+hb-1);
    fd=$fopen($sformatf("%s.gold",name),"r");
    for(idx=0;idx<wb+ab+hb;idx=idx+1) begin
       if (idx<wb) preload(wbase+64*idx,lines[idx]);
       else if (idx<wb+ab) preload(abase+64*(idx-wb),lines[idx]);
       else preload(hint+64*(idx-wb-ab),lines[idx]);
    end
    cycles=0; issues=0; reads=0; rq=0; windows=0; iar=0; wtr=0; htr=0; ia_cycles=0; seg=0;
    fork
      begin
        checksum=0;
        send_byte(8'ha5);
        for(k=0;k<20;k=k+1) begin
            send_byte(desc[8*k+:8]);
            checksum=checksum^desc[8*k+:8];
        end
        send_byte(checksum);
      end
      begin
        while ({dut.cmd_valid,dut.cmd_ready}!==2'b11) begin
           @(negedge ck);
           if (dut.led_error) $fatal(1,"UART rejected");
        end
        $display("BEGIN %s %t",name,$time);
        io_begin();
        counting=1;
        start_segment();
        @(negedge ck);
        while (dut.done!==1) begin
           if (is_ia!=ia_phase) begin
              stop_segment();
              if(is_ia) io_sample("A"); else io_sample("R");
              start_segment();
           end
           @(negedge ck);
        end
        counting=0;
        stop_segment();
        io_end();
        if (io_tristate!=={88{1'b1}} || io_rd!==0) $fatal(1,"DDR bus not released");
      end
    join
    @(negedge ck);
    $fclose(fd);
    if (iar!=ab || wtr!=wb-hit*2048 || htr!=hb || reads!=rq || issues!=expected_issues || windows!=pb ||
        dut.led_done!==1 || dut.led_error!==0 || ia_cycles==0) $fatal(1,"bad counters %s issues=%d windows=%d",name,issues,windows);
    $display("V5_POWER_PASS %s %0d %0d %0d %0d %0d",name,cycles,ia_cycles,issues,reads,windows);
    $fflush();
    op++;
    repeat(64) @(negedge ck);
 end
 if(!op) $fatal(1,"no commands");
 $display("GROUP_PASS %0d",op);
 $finish;
end
