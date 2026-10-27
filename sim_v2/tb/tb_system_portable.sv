// Full real-DUT regression without UVM dependency. The same internal
// protocol/accounting checkers are instantiated by the UVM system TB.
`timescale 1ns/1ps
`include "config_v2.vh"
module tb_system_portable;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=1;
    reg load_valid=0, cmd_valid=0;
    wire load_ready, cmd_ready;
    reg [161:0] load_payload=0;
    reg [127:0] cmd_payload=0;
    wire load_rsp_valid, out_valid, status_valid, busy;
    reg load_rsp_ready=0, out_ready=0, status_ready=0;
    wire [25:0] load_rsp_payload;
    wire [90:0] out_payload;
    wire [279:0] status_payload;
    reg force_out_stall=0, force_status_stall=0;
    reg [31:0] rng=1;
    integer seed=1,fd,scan,cycles=0;
    integer completed=0,cancelled=0,matched=0;
    integer expected_count=0,received=0,expected_issued=0,expected_skipped=0,expected_code=0;
    integer abort_point, timeout_count;
    reg [90:0] expected [0:2047];
    reg active=0, status_seen=0;
    reg [63:0] busy_cycles=0, stall_cycles=0;
    reg [279:0] expected_status, frozen_status;
    reg [25:0] load_expected;
    reg [127:0] command;
    string vectors,op;
    bsc_accel_v2 dut (
        .clk(clk), .rst(rst),
        .load_valid(load_valid), .load_ready(load_ready), .load_payload(load_payload),
        .load_rsp_valid(load_rsp_valid), .load_rsp_ready(load_rsp_ready), .load_rsp_payload(load_rsp_payload),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_payload(cmd_payload),
        .out_valid(out_valid), .out_ready(out_ready), .out_payload(out_payload),
        .status_valid(status_valid), .status_ready(status_ready), .status_payload(status_payload), .busy(busy)
    );
    `include "v2_core_checks.svh"
    // A private deterministic RNG avoids simulator-specific $urandom seeding.
    always @(negedge clk) begin
        rng = rng ^ (rng << 13); rng = rng ^ (rng >> 17); rng = rng ^ (rng << 5);
        load_rsp_ready = !rst && (rng[1:0]!=0);
        out_ready = !rst && !force_out_stall && (rng[4:2]==0 || cycles%37==0);
        status_ready = !rst && !force_status_stall && (rng[7:5]==0 || cycles%31==0);
    end
    always @(posedge clk) begin
        cycles=cycles+1;
        if (cycles>3000000) $fatal(1,"SYSTEM_TIMEOUT");
        if (rst) begin
            if(active) cancelled=cancelled+1;
            active=0;status_seen=0;received=0;busy_cycles=0;stall_cycles=0;
        end else begin
            if(active) begin
                if(!busy || load_ready || cmd_ready) $fatal(1,"JOB_ISOLATION");
                if(!status_seen && !status_valid) busy_cycles=busy_cycles+1;
                if(out_valid && !out_ready && !status_seen) stall_cycles=stall_cycles+1;
            end
            if(cmd_valid && cmd_ready) begin
                active=1;status_seen=0;received=0;busy_cycles=0;stall_cycles=0;
            end
            if(out_valid && out_ready) begin
                if(!active || received>=expected_count) $fatal(1,"EXTRA_OUTPUT");
                if(out_payload!==expected[received])
                    $fatal(1,"SYSTEM_MISMATCH job=%0d ordinal=%0d got=%h expected=%h",
                           command[23:8],received,out_payload,expected[received]);
                received=received+1;matched=matched+1;
            end
            if(status_valid) begin
                if(!active || received!=expected_count) $fatal(1,"EARLY_STATUS");
                expected_status={stall_cycles,32'(received),32'(expected_skipped),
                                 32'(expected_issued),32'(expected_issued),busy_cycles,
                                 8'(expected_code),command[23:8]};
                if(!status_seen) begin
                    if(status_payload!==expected_status)
                        $fatal(1,"STATUS_MISMATCH got=%h expected=%h",status_payload,expected_status);
                    frozen_status=status_payload;status_seen=1;
                end else if(status_payload!==frozen_status) $fatal(1,"STATUS_NOT_FROZEN");
                if(status_ready) begin active=0;status_seen=0;completed=completed+1;end
            end
        end
    end
    task reset_dut;
        @(negedge clk);#1;rst=1;cmd_valid=0;load_valid=0;
        repeat(3) @(posedge clk);
        @(negedge clk);#1;rst=0;force_out_stall=0;force_status_stall=0;
    endtask
    task execute_command;
        integer before_completed;
        before_completed=completed;
        @(negedge clk);#1;
        force_out_stall=(abort_point==2);force_status_stall=(abort_point==3);
        cmd_payload=command;cmd_valid=1;
        do @(posedge clk); while(!cmd_ready);
        @(negedge clk);#1;cmd_valid=0;
        if(abort_point==1) begin repeat(5) @(posedge clk);reset_dut();end
        else if(abort_point==2 || abort_point==3) begin
            wait(abort_point==2 ? out_valid : status_valid);
            repeat(5) @(posedge clk);
            reset_dut();
        end else begin
            wait(completed==before_completed+1);
            @(negedge clk);#1;
        end
    endtask
    initial begin
        if(!$value$plusargs("VECTORS=%s",vectors)) $fatal(1,"missing VECTORS");
        scan=$value$plusargs("SEED=%d",seed);rng=seed;
        fd=$fopen(vectors,"r");if(fd==0)$fatal(1,"cannot open fixtures");
        reset_dut();
        while(!$feof(fd)) begin
            scan=$fscanf(fd,"%s",op);
            if(scan==1) begin
                if(op=="L") begin
                    @(negedge clk);#1;
                    scan=$fscanf(fd,"%h %h",load_payload,load_expected);
                    if(scan!=2)$fatal(1,"bad load fixture");
                    load_valid=1;
                    do @(posedge clk); while(!load_ready);
                    @(negedge clk);#1;load_valid=0;
                    do @(posedge clk); while(!(load_rsp_valid && load_rsp_ready));
                    if(load_rsp_payload!==load_expected)$fatal(1,"LOAD_RESPONSE");
                end else if(op=="J") begin
                    scan=$fscanf(fd,"%h %d %d %d %d",command,expected_issued,expected_skipped,expected_count,abort_point);
                    if(scan!=5 || expected_count<1 || expected_count>2048)$fatal(1,"bad job fixture");
                    expected_code=0;
                    for(integer i=0;i<expected_count;i=i+1) begin
                        scan=$fscanf(fd,"%h",expected[i]);if(scan!=1)$fatal(1,"bad output fixture");
                    end
                    if($test$plusargs("FAULT_EXPECTED") && completed==0)expected[0]=expected[0]^91'h1;
                    execute_command();
                end else if(op=="E") begin
                    scan=$fscanf(fd,"%h %d",command,expected_code);
                    if(scan!=2)$fatal(1,"bad error fixture");
                    expected_count=0;expected_issued=0;expected_skipped=0;abort_point=0;
                    execute_command();
                end else $fatal(1,"unknown fixture operation");
            end
        end
        repeat(5) @(posedge clk);
        if(active || completed!=53 || cancelled!=3 || matched==0)$fatal(1,"VACUOUS_OR_INCOMPLETE completed=%0d cancelled=%0d",completed,cancelled);
        $display("SIM_V2_SYSTEM_PORTABLE_PASS completed=%0d cancelled=%0d matched=%0d cycles=%0d seed=%0d",completed,cancelled,matched,cycles,seed);
        $finish;
    end
endmodule
