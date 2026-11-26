"""Audit cfg_col[0:1], then route a scratch copy with buffered scale write addresses."""
import argparse
import csv
from pathlib import Path
import shutil
import subprocess
import tempfile

AUDIT = r'''
open_checkpoint [lindex $argv 0]
set out [lindex $argv 1]
if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected bare core"}
set f [open [file join $out fanout.tsv] w]
puts $f "bit\tendpoint\thold_ns\tsetup_ns"
foreach bit {0 1} {
    set name [format {cfg_col[%d]} $bit]
    set port [get_ports -filter [format {NAME == "%s"} $name]]
    if {[llength $port] != 1} {error "Missing $name"}
    set slacks [dict create]
    foreach type {min max} {
        set paths [get_timing_paths -from $port -delay_type $type -max_paths 65536 -nworst 1]
        if {![llength $paths] || [llength $paths] >= 65536} {error "Empty or truncated $name $type"}
        foreach p $paths {
            dict set slacks [get_property ENDPOINT_PIN $p] $type [get_property SLACK $p]
        }
    }
    dict for {pin values} $slacks {
        puts $f [join [list $bit $pin [dict get $values min] [dict get $values max]] "\t"]
    }
}
close $f
close_design
'''

INSERT = '''
    // Physical experiment: one identity LUT per address bit per eight lanes.
    // Only the memory write subscript consumes the buffered net.
    wire [GROUP_W-1:0] scale_write_address [0:(LANES+7)/8-1];
    for (genvar block_idx=0; block_idx<(LANES+7)/8; block_idx=block_idx+1) begin : g_write_addr_block
        for (genvar addr_bit=0; addr_bit<GROUP_W; addr_bit=addr_bit+1) begin : g_write_addr_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_addr_buffer (
                .I0(cfg_group[addr_bit]), .O(scale_write_address[block_idx][addr_bit])
            );
        end
    end
'''


def inspect(dcp, directory, vivado):
    directory.mkdir()
    tcl = directory/'fanout.tcl'
    tcl.write_text(AUDIT)
    subprocess.run([vivado, '-mode', 'batch', '-source', str(tcl), '-tclargs',
                    str(dcp), str(directory)], cwd=directory, check=True)
    with (directory/'fanout.tsv').open() as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    margins = []
    for bit in ('0', '1'):
        ram = [r for r in rows if r['bit'] == bit and 'scales_reg' in r['endpoint']]
        if not ram:
            raise ValueError('No scale RAM endpoints for cfg_col bit '+bit)
        hold = min(float(r['hold_ns']) for r in ram)
        setup = min(float(r['setup_ns']) for r in ram)
        failing = sum(float(r['hold_ns']) < 0 for r in ram)
        print(f'{directory.name} bit {bit}: RAM pins={len(ram)} hold failures={failing} '
              f'worst hold={hold:.3f} ns worst setup={setup:.3f} ns', flush=True)
        margins.append((hold, setup))
    return margins


def variant(text):
    anchor = '    generate for (lane = 0;'
    target = 'scales[cfg_group] <= cfg_exp;'
    if text.count(anchor) != 1 or text.count(target) != 1:
        raise ValueError('Unexpected v2_row_drain layout')
    return text.replace(anchor, INSERT+'\n'+anchor).replace(
        target, 'scales[scale_write_address[lane/8]] <= cfg_exp;')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path, help='original standalone L64 routed DCP')
    parser.add_argument('--audit-only', action='store_true')
    args = parser.parse_args()
    dcp = args.baseline.resolve(strict=True)
    v2 = Path(__file__).resolve().parents[1]
    out = Path(tempfile.mkdtemp(dir=dcp.parent.parent, prefix='scale-addr-'))
    print('Results:', out, flush=True)
    import os
    vivado = os.environ.get('VIVADO', 'vivado')
    margins = inspect(dcp, out/'before', vivado)
    if args.audit_only:
        return 0
    if any(s <= max(0, -h) for h, s in margins):
        raise SystemExit('Insufficient worst-case setup headroom for the common delay experiment; see before/fanout.tsv')
    copy = out/'source/v2'
    for name in ('rtl', 'impl', 'scripts'):
        shutil.copytree(v2/name, copy/name)
    rtl = copy/'rtl/v2_row_drain.sv'
    rtl.write_text(variant(rtl.read_text()))
    route = out/'route'
    rc = subprocess.run(['bash', str(copy/'scripts/run_route.sh'), '--soft16-core',
                         str(route), '8', '256', '768', '5.000']).returncode
    candidate = route/'v2_gemm_core_routed.dcp'
    if candidate.exists():
        inspect(candidate, out/'after', vivado)
    summary = route/'summary.csv'
    if summary.exists():
        print(summary.read_text())
    return rc


if __name__ == '__main__':
    raise SystemExit(main())
