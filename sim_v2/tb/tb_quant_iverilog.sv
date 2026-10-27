// Portable real-RTL arithmetic/protocol regression, complementary to UVM.
// Oracle vectors come from Python exact rational arithmetic, not DUT code.
`timescale 1ns/1ps
module tb_quant_iverilog;
  import sim_v2_math_pkg::*;
  v2_quant_t oracle_q;
  localparam MAX_VECTORS = 100000;
  reg clk = 0;
  always #5 clk = ~clk;
  reg rst = 1, in_valid = 0, out_ready = 0;
  wire in_ready, out_valid;
  reg signed [31:0] in_acc = 0, in_bias = 0;
  reg signed [6:0] in_scale_exp = 0;
  reg in_out_int4 = 0;
  reg [81:0] in_meta = 0;
  wire signed [7:0] out_q;
  wire out_saturated;
  wire [81:0] out_meta;
  pot_quantizer dut(.*);

  reg [31:0] va[0:MAX_VECTORS-1], vb[0:MAX_VECTORS-1];
  reg [6:0] ve[0:MAX_VECTORS-1];
  reg vf[0:MAX_VECTORS-1], vs[0:MAX_VECTORS-1];
  reg [7:0] vq[0:MAX_VECTORS-1];
  reg [81:0] vm[0:MAX_VECTORS-1];
  integer queued_index[0:MAX_VECTORS-1], queued_cycle[0:MAX_VECTORS-1];
  integer count=0, sent=0, received=0, cancelled=0, head=0, tail=0;
  integer cycles=0, stalls=0, full_cycles=0, fd, scan, seed=1, dummy;
  reg [31:0] rng=1;
  integer reset_events=0, fault_expected=0;
  reg was_stalled=0, was_reset=1, source_accepted=0;
  reg [90:0] held_output;
  string vector_file;

  initial begin
    if (!$value$plusargs("VECTORS=%s", vector_file)) $fatal(1,"VECTORS plusarg required");
    dummy=$value$plusargs("SEED=%d",seed);
    dummy=$value$plusargs("FAULT_EXPECTED=%d",fault_expected);
    rng=seed; // Private xorshift stream, reproducible across simulators.
    fd=$fopen(vector_file,"r");
    if (!fd) $fatal(1,"Cannot open vectors: %s",vector_file);
    while (!$feof(fd)) begin
      if (count >= MAX_VECTORS) $fatal(1,"Too many vectors");
      scan=$fscanf(fd,"%h %h %h %h %h %h %h\n",va[count],vb[count],ve[count],vf[count],vq[count],vs[count],vm[count]);
      if (scan==7) begin
        oracle_q=v2_quantize($signed(va[count]),$signed(vb[count]),$signed(ve[count]),vf[count]?4:8);
        if (oracle_q.q!==vq[count] || oracle_q.saturated!==vs[count])
          $fatal(1,"SV oracle disagrees with independent Fraction golden at vector %0d",count);
        count=count+1;
      end
      else if (scan!=-1) $fatal(1,"Malformed vector line %0d, fields=%0d",count+1,scan);
    end
    $fclose(fd);
    if (count<100) $fatal(1,"Insufficient vector count: %0d",count);
    $display("SIM_V2_SV_ORACLE_PASS vectors=%0d",count);
    if (fault_expected) vq[0]=vq[0]^8'h01;
  end

  // Drive on the falling edge; scoreboard samples transfer values before NBA.
  always @(negedge clk) begin
    rng=rng^(rng<<13); rng=rng^(rng>>17); rng=rng^(rng<<5);
    rst=(cycles<4 || (cycles>=94 && cycles<96) || (cycles>=194 && cycles<196));
    if (rst) begin in_valid=0; out_ready=0; end
    else begin
      out_ready=(sent==count) ? 1 :
          ((cycles>=48 && cycles<64) || (cycles>=86 && cycles<98) ||
           (cycles>=186 && cycles<198)) ? 0 : (cycles<40 ? 1 : (rng[1:0]!=0));
      // A blocked source keeps the same valid item and all payload bits.
      if (!in_valid || source_accepted) begin
        in_valid=(sent<count) && (cycles<40 || rng[6:2]%5!=0);
        if (in_valid) begin
          in_acc=va[sent]; in_bias=vb[sent]; in_scale_exp=ve[sent];
          in_out_int4=vf[sent]; in_meta=vm[sent];
        end
      end
    end
  end

  always @(posedge clk) begin
    cycles=cycles+1;
    source_accepted=!rst && in_valid && in_ready;
    if (cycles>200000) $fatal(1,"Watchdog: sent=%0d received=%0d outstanding=%0d",sent,received,tail-head);
    if (rst) begin
      if (out_valid!==1'b0 || in_ready!==1'b0) $fatal(1,"Reset must suppress handshake outputs");
      if (!was_reset) reset_events=reset_events+1;
      cancelled=cancelled+(tail-head); head=tail;
      was_stalled=0;
    end else begin
      // Explicit four-state comparisons also work on Icarus versions whose
      // $isunknown temporary-concatenation handling is inconsistent.
      if ((in_ready!==1'b0 && in_ready!==1'b1) || (out_valid!==1'b0 && out_valid!==1'b1))
        $fatal(1,"Unknown handshake signal: in_ready=%b out_valid=%b",in_ready,out_valid);
      if (was_stalled && (!out_valid || {out_saturated,out_q,out_meta}!==held_output))
        $fatal(1,"Output changed while stalled");
      was_stalled=out_valid&&!out_ready;
      held_output={out_saturated,out_q,out_meta};
      if (was_stalled) stalls=stalls+1;
      if (in_valid&&!in_ready) full_cycles=full_cycles+1;
      if (out_valid&&out_ready) begin
        if (head==tail) $fatal(1,"Unexpected/duplicate output");
        if ({out_saturated,out_q,out_meta}!=={vs[queued_index[head]],vq[queued_index[head]],vm[queued_index[head]]})
          $fatal(1,"Mismatch vector=%0d q=%0d expected=%0d sat=%0d expected_sat=%0d meta=%h expected_meta=%h",
             queued_index[head],$signed(out_q),$signed(vq[queued_index[head]]),out_saturated,vs[queued_index[head]],out_meta,vm[queued_index[head]]);
        if (cycles<38 && cycles-queued_cycle[head]!=3) $fatal(1,"Unstalled latency must be three edges");
        head=head+1; received=received+1;
      end
      if (in_valid&&in_ready) begin
        queued_index[tail]=sent; queued_cycle[tail]=cycles;
        tail=tail+1; sent=sent+1;
      end
      if (tail-head>3) $fatal(1,"Elastic pipeline accepted more than three outstanding items");
      if (sent==count && head==tail) begin
        if (received==0 || sent!=received+cancelled || stalls==0 || full_cycles==0 || cancelled==0 || reset_events!=2)
          $fatal(1,"Vacuous/incomplete coverage: sent=%0d recv=%0d cancel=%0d stall=%0d full=%0d resets=%0d",
             sent,received,cancelled,stalls,full_cycles,reset_events);
        $display("SIM_V2_QUANT_PASS accepted=%0d received=%0d reset_cancelled=%0d stalls=%0d full=%0d cycles=%0d seed=%0d",
             sent,received,cancelled,stalls,full_cycles,cycles,seed);
        $finish;
      end
    end
    was_reset=rst;
  end
endmodule
