// Integration regression for shared storage, selective tile copies and sparse GEMM.
`timescale 1ns/1ps
`default_nettype none
module tb_v2_buffered_gemm;
`ifdef TB_FULL_BUFFER
    localparam P = 8, C = 256, K_MAX = 768, SHARED_WORDS = 183552, ROWS = K_MAX;
`else
    // 33 nibbles cross a 128-bit word boundary with a partial final word.
    localparam P = 2, C = 33, K_MAX = 21, SHARED_WORDS = 158, ROWS = 19;
`endif
    localparam AW = $clog2(SHARED_WORDS), KW = $clog2(K_MAX);
    localparam A_WORDS = (8*P+127)/128, W_WORDS = (4*C+127)/128;
    localparam A0 = 1, A1 = A0+ROWS*A_WORDS+1;
    localparam W0 = A1+ROWS*A_WORDS+1, W1 = SHARED_WORDS-ROWS*W_WORDS;

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;
    reg wr_valid = 0, load_valid = 0, load_act = 0, load_weight = 0, load_bank = 0;
    reg [AW-1:0] wr_word_addr = 0, load_act_base = 0, load_weight_base = 0;
    reg [127:0] wr_data = 0;
    reg [KW-1:0] load_k_last = ROWS-1, k_last = ROWS-1;
    reg cfg_we = 0, compute = 0, compute_bank = 0, first_tile = 1, skip_enable = 1;
    reg [1:0] digit_plane = 0;
    reg [$clog2(C)-1:0] cfg_col = 0;
    reg signed [6:0] cfg_exp = 0;
    reg drain = 0, out_ready = 1;
    wire wr_ready, load_ready, load_busy, load_done, load_error;
    wire cmd_ready, compute_done, drain_done, issue_valid, out_valid, out_last;
    wire [$clog2(P)-1:0] out_row;
    wire [$clog2(C)-1:0] out_col;
    wire signed [31:0] out_acc;
    wire [31:0] out_fp32;
    v2_buffered_gemm #(.P(P), .C(C), .K_MAX(K_MAX), .SHARED_WORDS(SHARED_WORDS)) dut (
        .weight_code(2'd0), .out_acc_vec(), .out_fp32_vec(), .out_lane_mask(), .*
    );

    // Signed A values in [-3,3] fit the selected low digit exactly.
    function automatic integer activation(input integer group_id, k, row_id);
        if ((group_id == 0 && (k % 4 == 1)) || (group_id == 1 && k < 16))
            activation = 0;
        else
            activation = ((group_id*3 + k + 2*row_id) % 7) - 3;
    endfunction

    function automatic integer weight_value(input integer group_id, k, col_id);
        weight_value = ((group_id*5 + k*3 + col_id + (col_id/32)*7) % 16) - 8;
    endfunction

    function automatic [127:0] weight_word(input integer group_id, k, w);
        integer lane, col;
        begin
            weight_word = '1;
            for (lane=0; lane<32; lane=lane+1) begin
                col = 32*w+lane;
                if (col<C) weight_word[4*lane+:4] = 4'(weight_value(group_id,k,col));
            end
        end
    endfunction

    function automatic integer retained_rows(input integer ag);
        integer k, p;
        reg keep;
        begin
            retained_rows = 0;
            for (k=0; k<ROWS; k=k+1) begin
                keep = 0;
                for (p=0; p<P; p=p+1)
                    if (activation(ag,k,p) != 0) keep = 1;
                if (keep) retained_rows = retained_rows + 1;
            end
        end
    endfunction

    function automatic [31:0] exact_float(input integer value);
        integer mag, topbit;
        begin
            mag = value < 0 ? -value : value;
            topbit = 0;
            while ((mag >> (topbit+1)) != 0) topbit = topbit+1;
            exact_float = (value == 0) ? 32'd0 :
                {value < 0, 8'(127+topbit), 23'(mag << (23-topbit))};
        end
    endfunction

    task automatic write_word(input integer addr, input reg [127:0] value);
        begin
            wr_valid = 1; wr_word_addr = AW'(addr); wr_data = value;
            #1;
            if (wr_ready !== 1'b1) $fatal(1,"host write blocked at %0d",addr);
            @(negedge clk);
            wr_valid = 0;
        end
    endtask

    task automatic preload(input bit is_weight, input integer group_id, base);
        integer k, w, lane, idx, words;
        reg [127:0] bits;
        begin
            words = is_weight ? W_WORDS : A_WORDS;
            for (k=0; k<ROWS; k=k+1)
                for (w=0; w<words; w=w+1) begin
                    bits = '1; // Padding must never become an operand.
                    if (is_weight) begin
                        bits = weight_word(group_id,k,w);
                    end else begin
                        for (lane=0; lane<16; lane=lane+1) begin
                            idx = 16*w+lane;
                            if (idx<P) bits[8*lane+:8] = 8'(activation(group_id,k,idx));
                        end
                    end
                    write_word(base+k*words+w,bits);
                end
        end
    endtask

    task automatic descriptor(input bit bank, a_en, w_en, input integer a_base, w_base,
                              input integer last_k = ROWS-1);
        begin
            load_bank = bank; load_act = a_en; load_weight = w_en;
            load_act_base = AW'(a_base); load_weight_base = AW'(w_base);
            load_k_last = KW'(last_k);
            load_valid = 1;
            #1;
            while (!load_ready) @(negedge clk);
            @(negedge clk);
            load_valid = 0;
            // An upstream source can change every field immediately after acceptance.
            load_bank = !bank; load_act = !a_en; load_weight = !w_en;
            load_act_base = ~AW'(a_base); load_weight_base = ~AW'(w_base);
            load_k_last = ~KW'(last_k);
        end
    endtask

    task automatic finish_load(input bit expect_error);
        begin
            if (expect_error) begin
                if (load_busy !== 1'b1 || load_done || load_error || dut.act_we || dut.weight_we)
                    $fatal(1,"invalid descriptor bypassed validation");
                @(negedge clk);
                if (load_done !== 1'b1 || load_busy || dut.act_we || dut.weight_we)
                    $fatal(1,"expected atomic rejection on validation edge");
            end
            while (load_done !== 1'b1) @(negedge clk);
            if (load_error !== expect_error)
                $fatal(1,"expected load_error=%b, observed %b",expect_error,load_error);
            @(negedge clk);
            if (load_done !== 1'b0 || load_error !== 1'b0 || load_busy !== 1'b0)
                $fatal(1,"load status did not return to idle");
        end
    endtask

    task automatic abort_load;
        begin
            if (load_busy !== 1'b1 || load_done !== 1'b0) $fatal(1,"abort missed the transfer");
            rst = 1;
            @(negedge clk);
            rst = 0;
            repeat (10) begin
                #1;
                if (load_busy || load_done || load_error || dut.act_we || dut.weight_we)
                    $fatal(1,"aborted load generated a late completion or local write");
                @(negedge clk);
            end
        end
    endtask

    integer computes = 0, issues = 0, reads = 0, ag = 0, wg = 0;
    integer k_ref, sum_ref;
    always @(posedge clk) begin
        if (!rst && issue_valid) issues = issues + 1;
        if (!rst && compute_done) computes = computes + 1;
        if (!rst && out_valid && out_ready) begin
            sum_ref = 0;
            for (k_ref=0; k_ref<ROWS; k_ref=k_ref+1)
                sum_ref = sum_ref + activation(ag,k_ref,reads/C)*weight_value(wg,k_ref,reads%C);
            if (out_row !== $clog2(P)'(reads/C) || out_col !== $clog2(C)'(reads%C) ||
                out_last !== (reads == P*C-1) || out_acc !== sum_ref || out_fp32 !== exact_float(sum_ref))
                $fatal(1,"A%0d W%0d output %0d: (%0d,%0d) %0d vs %0d, FP32 %h",
                       ag,wg,reads,out_row,out_col,out_acc,sum_ref,out_fp32);
            reads = reads + 1;
        end
    end

    task automatic check_drain(input integer a_group, w_group);
        begin
            ag = a_group; wg = w_group; reads = 0;
            drain = 1; #1;
            if (cmd_ready !== 1'b1) $fatal(1,"drain blocked");
            @(negedge clk);
            drain = 0;
            while (drain_done !== 1'b1) @(negedge clk);
            if (reads != P*C) $fatal(1,"drain transferred %0d/%0d",reads,P*C);
            @(negedge clk);
        end
    endtask

    task automatic compute_and_check(input bit bank, input integer a_group, w_group);
        integer prior_issues, prior_computes;
        begin
            prior_issues = issues; prior_computes = computes;
            compute_bank = bank; compute = 1; #1;
            if (cmd_ready !== 1'b1) $fatal(1,"compute rejected");
            @(negedge clk);
            compute = 0;
            while (computes == prior_computes) @(negedge clk);
            if (issues-prior_issues != retained_rows(a_group)) $fatal(1,"sparse issue count");
            check_drain(a_group,w_group);
        end
    endtask

    integer col, w, cycle = 0, load_start, fast_load_cycles;
    reg [127:0] first_act_word;
    always @(posedge clk) cycle = cycle+1;
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        if (W0+ROWS*W_WORDS > W1) $fatal(1,"test layout overlaps");
        preload(0,0,A0); preload(0,1,A1);
        preload(1,0,W0); preload(1,1,W1); // Last word is exactly SHARED_WORDS-1.
        wr_valid = 1; wr_word_addr = AW'(SHARED_WORDS); #1;
        if (wr_ready !== 1'b0) $fatal(1,"out-of-range host write accepted");
        @(negedge clk);
        wr_valid = 0;
        cfg_we = 1;
        for (col=0; col<C; col=col+1) begin
            cfg_col = $clog2(C)'(col);
            @(negedge clk);
        end
        cfg_we = 0;
        // Abort in the descriptor validation cycle, before any source read.
        descriptor(1,1,1,A0,W0);
        abort_load();

        descriptor(0,1,1,A0,W0);
        // The newly claimed bank and source range are protected immediately.
        compute_bank = 0;
        wr_valid = 1; wr_word_addr = AW'(A0); wr_data = 0; #1;
        if (load_busy !== 1'b1 || load_ready !== 1'b0 || cmd_ready !== 1'b0 || wr_ready !== 1'b0)
            $fatal(1,"validation window allowed a conflicting request");
        compute_bank = 1; wr_word_addr = 0; #1;
        if (cmd_ready !== 1'b1 || wr_ready !== 1'b1)
            $fatal(1,"validation blocked the other bank or an unrelated host write");
        wr_word_addr = AW'(W0+ROWS*W_WORDS-1); #1;
        if (wr_ready !== 1'b0) $fatal(1,"validation left weight range writable");
        @(negedge clk);
        wr_valid = 0;
        finish_load(0);

        // Same-bank simultaneous requests give compute priority.
        compute_bank = 0; compute = 1;
        load_bank = 0; load_valid = 1; #1;
        if (cmd_ready !== 1'b1 || load_ready !== 1'b0) $fatal(1,"same-bank arbitration");
        @(negedge clk);
        compute = 0; #1;
        if (load_ready !== 1'b0) $fatal(1,"overwriting active compute bank");
        load_valid = 0;
        descriptor(1,1,1,A0,W1);
        if (load_busy !== 1'b1 || computes != 0) $fatal(1,"no load/compute overlap");

        // A DMA producer can write elsewhere while the loader reads the descriptor.
        wr_valid = 1; wr_word_addr = AW'(W1); wr_data = 0; #1;
        if (wr_ready !== 1'b0) $fatal(1,"active source overwrite accepted");
        @(negedge clk);
        write_word(0,128'h01234567);
        while (computes == 0) @(negedge clk);
        if (!load_busy) $fatal(1,"expected longer copy for arbitration test");
        compute_bank = 1; compute = 1; #1;
        if (cmd_ready !== 1'b0) $fatal(1,"compute accepted partially loaded bank");
        @(negedge clk);
        compute = 0;
        finish_load(0);
        if (issues != retained_rows(0)) $fatal(1,"first sparse issue count");
        check_drain(0,0);
        compute_and_check(1,0,1);

        // Address for a disabled operand is deliberately outside the store.
        descriptor(0,1,0,A1,SHARED_WORDS); finish_load(0);
        compute_and_check(0,1,0); // Second token group reuses bank 0's weights.
        // W0 was deliberately unaligned; W1 is aligned to a complete W row.
        if (W0 % W_WORDS == 0 || W1 % W_WORDS != 0) $fatal(1,"bad alignment test layout");
        descriptor(0,0,1,SHARED_WORDS,W1);
        load_start = cycle;
        while (load_done !== 1'b1) @(negedge clk);
        fast_load_cycles = cycle - load_start;
        if (fast_load_cycles != ROWS+7)
            $fatal(1,"aligned W-only load took %0d cycles for %0d rows",fast_load_cycles,ROWS);
        finish_load(0);
        compute_and_check(0,1,1); // Next N group reuses bank 0's activations.
        descriptor(0,1,1,A0,W1+1); finish_load(1); // One word past the final location.
        descriptor(0,0,0,A0,W0); finish_load(1); // No enabled source.
        descriptor(0,1,0,A0,W0,K_MAX); finish_load(1); // Last legal index is K_MAX-1.
        compute_and_check(0,1,1); // Rejected descriptor left both operands intact.

        // Replace the first aligned W row with consecutive host writes. Its
        // final word and the W-only load descriptor are accepted on the same
        // edge. The loader's very first read needs all the new words.
        descriptor(0,1,0,A0,0); finish_load(0);
        for (w=0; w<W_WORDS; w=w+1)
            write_word(W1+w,128'd0);
        for (w=0; w<W_WORDS-1; w=w+1)
            write_word(W1+w,weight_word(1,0,w));
        wr_valid = 1;
        wr_word_addr = AW'(W1+W_WORDS-1);
        wr_data = weight_word(1,0,W_WORDS-1);
        load_valid = 1; load_act = 0; load_weight = 1;
        load_bank = 0; load_weight_base = AW'(W1); load_k_last = KW'(ROWS-1);
        #1;
        if (wr_ready !== 1'b1 || load_ready !== 1'b1)
            $fatal(1,"expected concurrent final write and load");
        @(negedge clk);
        wr_valid = 0; load_valid = 0;
        while (load_done !== 1'b1) @(negedge clk);
        if (load_error || load_busy) $fatal(1,"unexpected concurrent write/load status");
        compute_and_check(0,0,1); // Accept compute on the first available edge.

        // Abort a 1-row aligned load immediately before its final local write.
        // The memory contents survive reset, and all in-flight enables and
        // completion indications must be flushed.
        write_word(A0,128'd0);
        descriptor(1,0,1,0,W1,0);
        repeat (fast_load_cycles-ROWS-1) @(negedge clk);
        first_act_word = '1;
        for (col=0; col<P; col=col+1)
            first_act_word[8*col+:8] = 8'(activation(0,0,col));
        // A host write accepted one edge before reset must complete in BRAM.
        write_word(A0,first_act_word);
        abort_load();
        descriptor(1,1,1,A0,W1); finish_load(0);
        compute_and_check(1,0,1); // Fresh local load using retained shared RAM.
        $display("PASS buffered GEMM P=%0d C=%0d K_MAX=%0d shared_words=%0d computes=%0d aligned_W_cycles=%0d/%0d_rows",
                 P,C,K_MAX,SHARED_WORDS,computes,fast_load_cycles,ROWS);
        $finish;
    end

    initial begin
        repeat (3000 + (20+8*W_WORDS)*ROWS + 10*P*C) @(posedge clk);
        $fatal(1,"timeout waiting for buffered GEMM");
    end
endmodule
`default_nettype wire
