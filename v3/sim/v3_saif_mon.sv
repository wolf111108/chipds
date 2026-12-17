// Non-intrusive VCS gate-level SAIF monitor scoped to tb_v3_pi05_stream.core.
`timescale 1ns/1ps
module v3_saif_mon;
    string saif_out;
    initial begin
        if ($value$plusargs("saif_out=%s", saif_out)) begin
            $set_gate_level_monitoring("on");
            $set_toggle_region(tb_v3_pi05_stream.core);
            wait (tb_v3_pi05_stream.first_edge > 0);
            $toggle_start();
            wait ((tb_v3_pi05_stream.drained == 4 * tb_v3_pi05_stream.tiles) &&
                  (tb_v3_pi05_stream.run_softmax
                   ? (tb_v3_pi05_stream.sm_runs >= tb_v3_pi05_stream.expected_sm_runs &&
                      tb_v3_pi05_stream.sm_beats >= tb_v3_pi05_stream.expected_sm_beats)
                   : (tb_v3_pi05_stream.bypass_beats >= tb_v3_pi05_stream.expected_bypass_beats)));
            #1ps;
            $toggle_stop();
            $toggle_report(saif_out, 1.0e-9, tb_v3_pi05_stream.core);
            $display("SAIF_WRITTEN full start_cycle=%0d end_cycle=%0d path=%s",
                     tb_v3_pi05_stream.first_edge - 1, tb_v3_pi05_stream.cycle, saif_out);
        end
    end
endmodule
