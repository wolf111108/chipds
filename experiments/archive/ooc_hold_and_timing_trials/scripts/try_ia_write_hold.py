"""Try buffering only the IA BRAM write data on the routed scale-address variant."""
import argparse
import csv
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import try_scale_write_hold as scale

AUDIT = r'''
open_checkpoint [lindex $argv 0]
if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected standalone core"}
set f [open ia.tsv w]
puts $f "port\tendpoint\thold_ns\tsetup_ns"
set ports [get_ports -filter {NAME =~ "act_*"}]
foreach port $ports {
    set slacks [dict create]
    foreach type {min max} {
        set paths [get_timing_paths -quiet -from $port -delay_type $type -max_paths 65536 -nworst 1]
        if {[llength $paths] >= 65536} {error "Truncated fanout for $port"}
        foreach p $paths {
            set pin [get_property ENDPOINT_PIN $p]
            if {[string match "*u_mm_tile_ram_act/*" $pin]} {
                dict set slacks $pin $type [get_property SLACK $p]
            }
        }
    }
    dict for {pin values} $slacks {
        puts $f [join [list $port $pin [dict get $values min] [dict get $values max]] "\t"]
    }
}
close $f
close_design
'''

BUFFER = '''
    wire [8*P-1:0] ia_write_data [0:(WINDOW_SIZE+3)/4-1];
    for (genvar block_id=0; block_id<(WINDOW_SIZE+3)/4; block_id=block_id+1) begin : g_ia_data_block
        for (genvar b=0; b<8*P; b=b+1) begin : g_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_data_buffer (
                .I0(act_data[b]), .O(ia_write_data[block_id][b])
            );
        end
    end
'''


def variant(text):
    anchor = '    genvar lane;'
    port = '.wr_data(act_data)'
    if text.count(anchor) != 1 or text.count(port) != 1:
        raise ValueError('Unexpected IA storage implementation')
    return text.replace(anchor, BUFFER + anchor).replace(port, '.wr_data(ia_write_data[lane/4])')


def audit(dcp, out, vivado):
    out.mkdir()
    (out/'audit.tcl').write_text(AUDIT)
    subprocess.run([vivado, '-mode', 'batch', '-source', 'audit.tcl', '-tclargs', str(dcp)],
                   cwd=out, check=True)
    with (out/'ia.tsv').open() as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    groups = {}
    per_data = {}
    for row in rows:
        port = row['port']
        group = port.split('[')[0]
        values = float(row['hold_ns']), float(row['setup_ns'])
        groups.setdefault(group, []).append(values)
        if group == 'act_data':
            per_data.setdefault(port, []).append(values)
    for group, vals in sorted(groups.items()):
        print(out.name, group, 'pins', len(vals), 'hold failures', sum(h < 0 for h, _ in vals),
              'worst hold', min(h for h, _ in vals), 'worst setup', min(s for _, s in vals))
    expected = {f'act_data[{i}]' for i in range(64)}
    if per_data.keys() != expected:
        raise ValueError('Incomplete IA data pin coverage')
    return all(min(s for _, s in v) > max(0, -min(h for h, _ in v)) for v in per_data.values())


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('scale_run', type=Path, help='previous scale-addr-* run directory')
    p.add_argument('--audit-only', action='store_true')
    args = p.parse_args()
    base = args.scale_run.resolve(strict=True)
    dcp = (base/'route/v2_gemm_core_routed.dcp').resolve(strict=True)
    source = base/'source/v2'
    if 'u_addr_buffer' not in (source/'rtl/v2_row_drain.sv').read_text():
        raise ValueError('Expected scale-address variant sources')
    out = Path(tempfile.mkdtemp(prefix='ia-write-', dir=base.parent))
    print('Results:', out, flush=True)
    vivado = os.environ.get('VIVADO', 'vivado')
    enough = audit(dcp, out/'before_ia', vivado)
    if args.audit_only:
        return 0
    if not enough:
        raise SystemExit('At least one IA data bit lacks setup headroom; see before_ia/ia.tsv')
    copy = out/'source/v2'
    shutil.copytree(source, copy)
    rtl = copy/'rtl/mm_tile_frontend.sv'
    rtl.write_text(variant(rtl.read_text()))
    route = out/'route'
    rc = subprocess.run(['bash', str(copy/'scripts/run_route.sh'), '--soft16-core',
                         str(route), '8', '256', '768', '5.000']).returncode
    candidate = route/'v2_gemm_core_routed.dcp'
    if candidate.exists():
        audit(candidate, out/'after_ia', vivado)
        scale.inspect(candidate, out/'after_scale', vivado)
    if (route/'summary.csv').exists():
        print((route/'summary.csv').read_text())
    return rc


if __name__ == '__main__':
    raise SystemExit(main())
