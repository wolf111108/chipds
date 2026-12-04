// =====================================================================
// File / 文件: vcs_saif_mon.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// EN: Non-intrusive VCS gate-level SAIF monitor scoped to tb_bw.core.u_dut.
// CN: 面向 tb_bw.core.u_dut 的非侵入式 VCS 门级 SAIF 翻转率采集监控模块。
// =====================================================================
`timescale 1ns/1ps
module vcs_saif_mon;
    string saif_out;
    longint start_ns, duration_ns;
    initial begin
        if ($value$plusargs("saif_out=%s", saif_out)) begin
            $set_gate_level_monitoring("on");
            $set_toggle_region(tb_bw.core.u_dut);
            if ($value$plusargs("saif_start_ns=%d", start_ns) &&
                $value$plusargs("saif_duration_ns=%d", duration_ns)) begin
                #(start_ns * 1ns);
                $toggle_start();
                #(duration_ns * 1ns);
                $toggle_stop();
                $toggle_report(saif_out, 1.0e-9, tb_bw.core.u_dut);
                $display("SAIF_WRITTEN window start_ns=%0d duration_ns=%0d path=%s",
                         start_ns, duration_ns, saif_out);
            end else begin
                wait (tb_bw.first_edge > 0);
                $toggle_start();
                wait (tb_bw.drained == 4 * tb_bw.tiles);
                #1ps;
                $toggle_stop();
                $toggle_report(saif_out, 1.0e-9, tb_bw.core.u_dut);
                $display("SAIF_WRITTEN full start_cycle=%0d end_cycle=%0d path=%s",
                         tb_bw.first_edge - 1, tb_bw.cycle, saif_out);
            end
        end
    end
endmodule
