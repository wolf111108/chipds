from pathlib import Path as P
import difflib
base=P('../fig7.sf03ddfL/baseline')
def change(path,a,b):
    assert a in path.read_text(),a
    path.write_text(path.read_text().replace(a,b))
def rtl(name,transform):
    p=P('fresh/prepared_rtl')/name
    old=(base/'prepared_rtl'/name).read_text()
    new=transform(old)
    assert old!=new
    p.write_text(new)
    with open('fresh/rtl.diff','a') as f:
        f.writelines(difflib.unified_diff(old.splitlines(True),new.splitlines(True),name,name))
def local_shift(s):
    s=s.replace('wire [C-1:0] column_shift;', 'wire [C-1:0] column_shift [0:P/2-1];')
    i=s.index('        if (DRAIN_LANES > 1) begin : g_vector_shift')
    j=s.index('        for (pair_index',i)
    s=s[:i]+s[j:]
    return s.replace('            // One local snapshot',"""            // Local registered copy of the same reservation for each PE pair.
            for (genvar sc=0; sc<C; sc=sc+1) begin : g_pair_shift
                if (DRAIN_LANES>1) begin
                    (* keep="true", DONT_TOUCH="yes" *) v2_drain_enable_ff u_shift (
                        .clk(clk),
                        .enable_d(shift_reserve && reserve_group == DRAIN_GROUP_W'(sc % DRAIN_GROUPS)),
                        .enable_q(column_shift[pair_index][sc]));
                end else assign column_shift[pair_index][sc]=1'b0;
            end
            // One local snapshot""").replace('column_shift[col_base + offset]', 'column_shift[pair_index][col_base + offset]')
rtl('v4_pe_array.sv',local_shift)
# On start the first address is exactly run_bank[9:0]. Later reads increment
# the stored base. Keep the command decode out of the carry chain.
rtl('v4_tile_frontend.sv',lambda s:s.replace('assign read_a_window = read_cmd[9:0] + next_window;',"""wire [9:0] lookahead_row = bank_q[9:0] + WINDOW_AW'(fetch_window_q + 1'b1);
        assign read_a_window = start ? run_bank[9:0] : lookahead_row;"""))
p=P('fresh/prepared_rtl/files.f')
p.write_text(''.join(str(p.parent.absolute()/P(f).name)+'\n' for f in p.read_text().splitlines()))
t=(base/'build.tcl').read_text()
header=t[:t.index('stage generate_ip')]
capture=t[t.index('proc capture_route'):t.index('lassign [capture_route first]')]
reports=t[t.index('stage reports'):]
P('incremental/opt.tcl').write_text(header+capture+'''
stage open_checkpoint
open_checkpoint [file join $::env(BASE) routed.dcp]
if {[get_property PERIOD [get_clocks clk_pll_i]] != 5.0} {error "Expected J1 UI 200 MHz"}
report_timing -delay_type max -nworst 1 -max_paths 25 -file initial_paths.rpt
stage postroute_phys_opt
phys_opt_design -directive AggressiveExplore
stage reroute
route_design -directive HigherDelayCost -tns_cleanup
lassign [capture_route first] wns whs
if {$wns < 0 || $whs < 0} {
    stage second_phys_opt
    if {$whs < 0} {
        phys_opt_design -directive ExploreWithHoldFix
    } else {
        phys_opt_design -placement_opt -routing_opt
    }
    stage second_reroute
    route_design -directive NoTimingRelaxation -tns_cleanup
    capture_route .
} else {
    foreach f {routed.dcp routed_status.rpt routed_timing.rpt} {file copy [file join first $f] $f}
}
'''+reports)
P('fresh/build.tcl').write_text(t.replace(' -c ../rtl.sha256',' -c ../fresh.sha256').replace('route_design -directive Explore\n','route_design -directive NoTimingRelaxation -tns_cleanup\n'))
