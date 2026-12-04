"""Explain the lane-2 mismatch from an existing capture and verify a two-bit fixture fix."""
import argparse
import json
import os
from pathlib import Path
import tempfile

import check_channels as channels
import check_fixture_bit0 as fixture


def signed_w4(word):
    nibble = (word >> 32) & 15
    return (nibble ^ 8) - 8


def replay(capture, snapshot):
    # PE[7,8], first tile, plane 0. Negative digits include the low-plane correction.
    state = {}
    n = ref = observed = 0
    with (capture/'channels.vcd').open() as wave, (snapshot/'act.mem').open() as a, (snapshot/'weight.mem').open() as w:
        ids = channels.header(wave)
        clk = ids[channels.TB+'clk']
        def sample(path):
            return int(state[ids[path]], 2)
        for _, changes in channels.event_groups(wave):
            if state.get(clk) == '0' and changes.get(clk) == '1' and state.get(ids[channels.TB+'act_we']) == '1' and sample(channels.TB+'tile_bank') == 0:
                if (sample(channels.TB+'tile_addr'), sample(channels.DUT+'weight_we'),
                    sample(channels.DUT+'weight_bank'), sample(channels.DUT+'weight_addr')) != (n, 1, 0, n):
                    raise ValueError(f'unexpected write at K={n}')
                want = int(next(w), 16)
                if sample(channels.TB+'weight_data') != want:
                    raise ValueError(f'TB weight differs from file at K={n}')
                raw = (int(next(a),16) >> 56) & 255
                digit = -(((raw ^ 255) & 3) + 1) if raw >= 128 else raw & 3
                ref += digit * signed_w4(want)
                observed += digit * signed_w4(sample(channels.DUT+'weight_data'))
                n += 1
                if n == 720:
                    break
            state.update(changes)
    if n != 720:
        raise ValueError(f'incomplete capture: {n} writes')
    return dict(reference=ref, from_dut_writes=observed, delta=observed-ref)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path, help='channels-* directory from the C snapshot')
    parser.add_argument('--verify', action='store_true', help='build a fresh snapshot and run both scoreboards')
    args = parser.parse_args()
    capture = args.capture.resolve()
    previous = json.loads((capture/'report.json').read_text())
    if previous.get('status') != 'DIFFERENCES' or previous.get('bad_write_channels') != [8]:
        parser.error('expected the original capture with bad_write_channels=[8]')
    snapshot = Path(previous['snapshot'])
    result = replay(capture, snapshot)
    print('Original capture:', result, flush=True)
    if (result['reference'], result['from_dut_writes']) != (250, 292):
        raise SystemExit('Original capture does not reproduce lane 2. Check inputs before rebuilding.')
    if not args.verify:
        return
    here = Path(__file__).resolve().parent
    dense = capture.parent
    out = Path(tempfile.mkdtemp(prefix='verify-w32-', dir=dense))
    print('Verification output:', out, flush=True)
    original = (dense.parent/'fixture.svh').read_text()
    pin = fixture.PIN.replace('[0]', '[32]')
    bind = fixture.BIND.replace('[0]', '[32]')
    if original.splitlines().count(bind) != 1:
        raise ValueError('expected one original bit-32 binding')
    staged = out/'fixture-w32.svh'
    staged.write_text(original.replace(bind, f'initial begin wait (rst == 0); #1; force {pin} = weight_data[32]; end'))
    report = dict(status='INCOMPLETE', original=result)
    try:
        glbl = Path(os.environ['XILINX_VIVADO'])/'data/verilog/src/glbl.v'
        # run_case(C) adds the previously verified delayed binding for bit 0.
        check = fixture.run_case('C', out, dense, here/'tb_stream.sv', staged, glbl,
                                 (here/'probe_weight_write.tcl').read_text())
        report['bit0_tracks_input'] = check['tracks_input']
        work = out/'C'
        report['channels'] = channels.analyze(work, channels.capture(work, out), out)
        if check['tracks_input'] and report['channels']['status'] == 'MATCH':
            report['full'] = fixture.verify_snapshot(work, here)
        full = report.get('full', {})
        ok = full.get('dense') == 'PASS' and full.get('skip') == 'PASS'
        report['status'] = 'VERIFIED' if ok else 'FAILED'
    finally:
        summary = json.dumps(report, indent=2)
        (out/'report.json').write_text(summary+'\n')
        print(summary)
    return 0 if ok else 1


if __name__ == '__main__':
    raise SystemExit(main())
