#!/usr/bin/env python3
"""One entry point for independent models, real RTL and UVM regressions.

Exit codes: 0=passed (or explicitly requested dry-run); 1=failed;
2=missing tool/input. Logs and JSON receipts are kept under sim_v2/out.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
UNITS = ['job_controller', 'job_controller_completion', 'operand_store', 'bsc_frontend', 'bsc_prepare_bank', 'bsc_zero_mask',
         'bsc_addr_compact', 'sparse_issue', 'operand_join', 'dsp_mac_array', 'result_reader', 'pot_quantizer']
SYSTEM_TESTS = ['smoke', 'random', 'backpressure', 'negative', 'reset', 'arbitration', 'modes']


def executable(name, environment=None):
    value = os.environ.get(environment or name.upper(), name)
    found = shutil.which(value)
    if not found:
        raise FileNotFoundError(f'TOOL_MISSING: {value}; set {environment or name.upper()} or add it to PATH')
    return found


def run_step(command, log, timeout, dry_run=False):
    print('+ ' + shlex.join(str(x) for x in command), flush=True)
    if dry_run:
        return 0, ''
    process = subprocess.Popen(command, cwd=ROOT, text=True, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, start_new_session=(os.name == 'posix'))
    try:
        output, _ = process.communicate(timeout=timeout)
        code = process.returncode
    except subprocess.TimeoutExpired:
        # EDA drivers often spawn compiler/simulator children. Stop the whole
        # process group on POSIX so a failed run does not leave work running.
        try:
            if os.name == 'posix':
                os.killpg(process.pid, signal.SIGKILL)
            else:
                process.kill()
        except ProcessLookupError:
            pass
        output, _ = process.communicate()
        output += f'\nRUNNER_TIMEOUT after {timeout}s\n'
        code = 1
    log.parent.mkdir(parents=True, exist_ok=True)
    log.write_text(output)
    print('\n'.join(output.splitlines()[-18:]))
    return code, output


def require_uvm_pass(output, model_only=False):
    marker = 'SIM_V2_MODEL_PASS' if model_only else 'SIM_V2_UVM_PASS'
    counts = re.findall(r'^\s*(?:#\s*)?UVM_(ERROR|FATAL)\s*:\s*(\d+)', output, re.MULTILINE)
    seen = {kind for kind, _ in counts}
    return marker in output and seen == {'ERROR', 'FATAL'} and all(int(value) == 0 for _, value in counts)


def checker_detected(fault_code, log, marker):
    """A negative vector counts as detected when its marker appears in a run
    that reported failure. VCS prints a Fatal banner but still exits 0, so the
    exit code alone is not a portable signal."""
    if marker not in log:
        return False
    return fault_code != 0 or re.search(r'^Fatal:', log, re.MULTILINE) is not None


def portable_commands(args, out, top, sources, includes, defines, vectors):
    """Compile the same real RTL testbench with either portable simulator."""
    plus = ([] if vectors is None else ['+VECTORS=' + str(vectors)]) + [f'+SEED={args.seed}']
    find = (lambda name, environment: name) if args.dry_run else executable
    if args.rtl_sim == 'verilator':
        compiler = find('verilator', 'VERILATOR')
        obj = out / 'obj'
        flags = shlex.split(os.environ.get('VERILATOR_FLAGS', ''))
        return [[compiler, '--binary', '--timing', '--assert', '-j', '2', '-Wno-fatal',
                 '-CFLAGS', '-std=c++20', *flags, *includes, *defines,
                 '--top-module', top, '--Mdir', str(obj), *sources],
                [str(obj / ('V' + top)), *plus]]
    if args.rtl_sim == 'vcs':
        # VCS reads include and define options as +incdir+/+define+; the -I/-D
        # aliases are silently reclassified as unused VPI attributes, so a
        # profile passed that way would fall back to the header defaults.
        compiler = find('vcs', 'VCS')
        binary = out / 'simv'
        options = ['+incdir+' + value[2:] if value.startswith('-I') else
                   '+define+' + value[2:] if value.startswith('-D') else value
                   for value in (*includes, *defines)]
        return [[compiler, '-full64', '-sverilog', '-timescale=1ns/1ps', *options,
                 *sources, '-top', top, '-Mdir=' + str(out / 'csrc'), '-o', str(binary)],
                [str(binary), *plus]]
    compiler = find('iverilog', 'IVERILOG')
    runtime = find('vvp', 'VVP')
    binary = out / (top + '.vvp')
    return [[compiler, '-g2012', *includes, *defines, '-s', top, '-o', str(binary), *sources],
            [runtime, str(binary), *plus]]


def uvm_commands(args, out):
    target = args.target
    test = args.test or ('v2_system_smoke_test' if target == 'system' else 'v2_pot_quantizer_test')
    if not re.fullmatch(r'v2_[a-z0-9_]+', test):
        raise ValueError('test must be a v2 UVM class name')
    top = 'tb_' + target
    sources = ['-f', str(ROOT / f'sim_v2/filelists/{target}.f')]
    defines = [f'+define+SIM_V2_P={args.p}', f'+define+SIM_V2_C={args.c}']
    if test == 'v2_system_model_selftest':
        defines.append('+define+SIM_V2_MODEL_SELFTEST')
    uvm = []
    if args.uvm_home:
        src = Path(args.uvm_home).resolve() / 'src'
        if not (src / 'uvm_pkg.sv').is_file():
            raise FileNotFoundError(f'UVM_HOME does not contain src/uvm_pkg.sv: {args.uvm_home}')
        uvm = [f'+incdir+{src}', '+define+UVM_NO_DPI', str(src / 'uvm_pkg.sv')]
    plus = [f'+UVM_TESTNAME={test}', f'+V2_TIMEOUT_CYCLES={args.cycles}', f'+V2_SEED={args.seed}',
            f'+V2_NUM_JOBS={args.jobs}', '+UVM_VERBOSITY=UVM_LOW']
    plus.extend('+' + value.lstrip('+') for value in args.plusarg)
    find = (lambda name: name) if args.dry_run else executable
    if args.sim == 'vcs':
        compiler = find('vcs')
        build = [compiler, '-full64', '-sverilog', '-timescale=1ns/1ps',
                 *(uvm if uvm else ['-ntb_opts', 'uvm-1.2']), *defines, *sources,
                 '-top', top, '-Mdir=' + str(out / 'csrc'), '-o', str(out / 'simv')]
        return test, [build, [str(out / 'simv'), f'+ntb_random_seed={args.seed}', *plus]]
    if args.sim == 'xrun':
        return test, [[find('xrun'), '-64bit', '-sv', '-timescale', '1ns/1ps',
                       *(uvm if uvm else ['-uvm']), *defines, *sources, '-top', top,
                       '-xmlibdirname', str(out / 'xcelium.d'), '-seed', str(args.seed), *plus]]
    if args.sim == 'verilator':
        if not uvm:
            raise FileNotFoundError('Verilator requires --uvm-home/UVM_HOME (Accellera UVM sources)')
        compiler = 'verilator' if args.dry_run else executable('verilator', 'VERILATOR')
        flags = shlex.split(os.environ.get('VERILATOR_FLAGS', ''))
        obj = out / 'obj'
        build = [compiler, '--binary', '--timing', '--assert', '-Wno-fatal', '-j', '4',
                 '-CFLAGS', '-std=c++20 -O0', *flags, *uvm, *defines, *sources,
                 '--top-module', top, '--Mdir', str(obj)]
        return test, [build, [str(obj / ('V' + top)), f'+verilator+seed+{args.seed}', *plus]]
    if not uvm:
        raise FileNotFoundError('Questa source build requires --uvm-home/UVM_HOME; use an installed Accellera UVM source root')
    work = str(out / 'work')
    return test, [[find('vlib'), work],
                  [find('vlog'), '-sv', '-mfcu', '-timescale', '1ns/1ps', '-work', work,
                   *uvm, *defines, *sources],
                  [find('vsim'), '-c', '-lib', work, top, '-sv_seed', str(args.seed),
                   *plus, '-do', 'run -all; quit -f']]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['list', 'models', 'quant', 'lint', 'uvm', 'dsp', 'core', 'bram'])
    parser.add_argument('--sim', choices=['vcs', 'xrun', 'questa', 'verilator'], default='vcs')
    parser.add_argument('--rtl-sim', choices=['iverilog', 'verilator', 'vcs'], default='iverilog',
                        help='portable quant/core/DSP/BRAM backend; UVM uses --sim')
    parser.add_argument('--target', choices=['system', 'units', 'all'], default='units')
    parser.add_argument('--test')
    parser.add_argument('--seed', type=int, default=1)
    parser.add_argument('--jobs', type=int, default=8)
    parser.add_argument('--cycles', type=int, default=2000000)
    parser.add_argument('--timeout', type=int, default=900, help='wall-clock seconds per tool command')
    parser.add_argument('--uvm-home', default=os.environ.get('UVM_HOME'))
    parser.add_argument('--p', type=int, default=8)
    parser.add_argument('--c', type=int, default=256)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--plusarg', action='append', default=[])
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('--check-checker', action='store_true', help='quant/core/bram: inject a wrong oracle value; require detection')
    args = parser.parse_args()
    if args.p not in (2, 4, 8) or not (16 <= args.c <= 256 and args.c % 16 == 0):
        parser.error('profile requires P=2/4/8, C=16..256 multiple of 16')
    if min(args.seed, args.jobs, args.cycles, args.timeout) <= 0:
        parser.error('seed, jobs, cycles and timeout must be positive')
    if args.target == 'all' and args.action == 'uvm':
        parser.error('run one UVM target at a time; use scripts/regress.py for a suite')
    if args.action == 'list':
        print(json.dumps({'unit_tests': ['v2_' + name + '_test' for name in UNITS],
                          'system_tests': ['v2_system_' + name + '_test' for name in SYSTEM_TESTS],
                          'model_only': ['v2_system_model_selftest']}, indent=2))
        return 0
    now = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out = (args.output or ROOT / f'sim_v2/out/{args.action}_{args.seed}_{now}').resolve()
    out.mkdir(parents=True, exist_ok=True)
    receipt = {'action': args.action, 'seed': args.seed, 'profile': {'P': args.p, 'C': args.c},
               'timestamp_utc': now, 'status': 'planned' if args.dry_run else 'running',
               'commands': [], 'logs': [], 'test': args.test, 'simulation': args.action in ('quant', 'uvm', 'dsp', 'core', 'bram')}
    receipt['git_commit'] = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    receipt['source_dirty'] = bool(subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT, text=True).strip())
    status = 0
    try:
        if args.action == 'models':
            if not (ROOT / 'sim_v2/tests/test_models.py').is_file():
                raise FileNotFoundError('Reference-model tests are missing: sim_v2/tests/test_models.py')
            command = [sys.executable, '-m', 'unittest', 'discover', '-s', 'sim_v2/tests', '-p', 'test_*.py', '-v']
            receipt['commands'].append(command)
            status, output = run_step(command, out / 'models.log', args.timeout, args.dry_run)
            # unittest with zero discovered tests is not a successful reference regression.
            if not args.dry_run and not re.search(r'Ran [1-9]\d* tests?', output):
                status = 1
        elif args.action == 'lint':
            command = [sys.executable, 'sim_v2/scripts/lint_sv.py', '--target', args.target,
                       '--p', str(args.p), '--c', str(args.c)]
            if args.uvm_home:
                command.extend(['--uvm-home', args.uvm_home])
            receipt['commands'].append(command)
            status, output = run_step(command, out / 'lint.log', args.timeout, args.dry_run)
        elif args.action == 'dsp':
            if args.rtl_sim in ('verilator', 'vcs'):
                sources = ['rtl/dsp/' + name + '.sv' for name in
                           ('dsp48e1_mul_model', 'dsp48e1_mul', 'bg_dsp_pack_2x2', 'bg_dsp_mac_2x2')]
                sources.append('tests/dsp/tb_dsp_packing.sv')
                commands = [[sys.executable, 'tests/dsp/check_packing_math.py'],
                            *portable_commands(args, out, 'tb_dsp_packing', sources, [], [], None)]
                for index, command in enumerate(commands):
                    receipt['commands'].append(command)
                    status, output = run_step(command, out / f'dsp_{index}.log', args.timeout, args.dry_run)
                    if status: break
                    if index == 0 and not args.dry_run:
                        status = int(not re.search(r'^PASS packing mathematics: [1-9]\d* combinations', output, re.MULTILINE))
                        if status: break
                if not args.dry_run and not status:
                    status = int(not re.search(r'^PASS backend=0 cycles=[1-9]\d* packed_checks=[1-9]\d* commits=[1-9]\d* dense_jobs=32$', output, re.MULTILINE))
                receipt['dsp_backends'] = [0]  # Vendor library remains a separate Icarus/Vivado acceptance.
            else:
                # The preserved legacy script resolves these tools from PATH.
                if not args.dry_run:
                    for tool in ('bash', 'python3', 'iverilog', 'vvp'):
                        if not shutil.which(tool):
                            raise FileNotFoundError(f'TOOL_MISSING: {tool}; tests/dsp/run.sh requires it on PATH')
                command = ['bash', 'tests/dsp/run.sh']
                receipt['commands'].append(command)
                status, output = run_step(command, out / 'dsp.log', args.timeout, args.dry_run)
                if not args.dry_run and not status:
                    math_pass = re.search(r'^PASS packing mathematics: [1-9]\d* combinations', output, re.MULTILINE)
                    backends = (0, 1) if os.environ.get('UNISIM_DIR') else (0,)
                    rtl_pass = all(re.search(
                        rf'^PASS backend={backend} cycles=[1-9]\d* packed_checks=[1-9]\d* commits=[1-9]\d* dense_jobs=32$',
                        output, re.MULTILINE) for backend in backends)
                    status = int(not (math_pass and rtl_pass))
        elif args.action == 'bram':
            receipt['bram_backend'] = 'behavioral'
            receipt['subtests'] = []
            cases = [(f'primitive_{depth}', 'tb_bram_sdp_128',
                      [f'-DTB_BRAM_DEPTH={depth}'], 'SIM_V2_BRAM_PASS', 'BRAM_MISMATCH')
                     for depth in (1, 17, 768)]
            cases.append(('store', 'tb_operand_store_bram', [],
                          'SIM_V2_STORE_BRAM_PASS', 'STORE_MISMATCH'))
            for name, top, extra_defines, marker, mismatch in cases:
                build_dir = out / name
                build_dir.mkdir(exist_ok=True)
                commands = portable_commands(args, build_dir, top,
                    ['-f', 'rtl_v2/filelist_v2.f', f'sim_v2/tb/{top}.sv'],
                    ['-Irtl_v2'], [f'-DV2_P={args.p}', f'-DV2_C={args.c}', *extra_defines], None)
                for index, command in enumerate(commands):
                    receipt['commands'].append(command)
                    status, output = run_step(command, out / f'{name}_{index}.log', args.timeout, args.dry_run)
                    if status: break
                if not args.dry_run and not status:
                    status = int(marker not in output)
                result = {'name': name, 'status': 'planned' if args.dry_run else ('failed' if status else 'passed')}
                if not args.dry_run and not status:
                    result['pass_line'] = next(line for line in output.splitlines() if marker in line)
                receipt['subtests'].append(result)
                if args.check_checker and not args.dry_run and not status:
                    command = commands[1] + ['+FAULT_EXPECTED=1']
                    receipt['commands'].append(command)
                    fault_code, fault_log = run_step(command, out / f'{name}_negative.log', args.timeout)
                    result['checker_detected_corruption'] = checker_detected(fault_code, fault_log, mismatch)
                    status = int(not result['checker_detected_corruption'])
                if status: break
        elif args.action == 'core':
            from sim_v2.scripts.gen_system_vectors import generate
            vectors = out / 'system_vectors.mem'
            if not args.dry_run:
                receipt['fixture'] = generate(vectors, args.seed, args.p, args.c)
            commands = portable_commands(args, out, 'tb_system_portable',
                ['-f', 'rtl_v2/filelist_v2.f', 'sim_v2/assertions/v2_rv_assertions.sv',
                 'sim_v2/assertions/v2_core_accounting.sv', 'sim_v2/tb/tb_system_portable.sv'],
                ['-I.', '-Irtl_v2', '-Isim_v2/assertions'],
                [f'-DV2_P={args.p}', f'-DV2_C={args.c}'], vectors)
            for index, command in enumerate(commands):
                receipt['commands'].append(command)
                status, output = run_step(command, out / f'core_{index}.log', args.timeout, args.dry_run)
                if status: break
            if not args.dry_run and not status:
                receipt['counts'] = dict(re.findall(r'(completed|cancelled|matched|cycles)=(\d+)', output))
                status = int('SIM_V2_SYSTEM_PORTABLE_PASS' not in output or
                             int(receipt['counts'].get('completed', 0)) != receipt['fixture']['completed'] or
                             int(receipt['counts'].get('cancelled', 0)) != receipt['fixture']['cancelled'])
            if args.check_checker and not args.dry_run and not status:
                command = commands[1] + ['+FAULT_EXPECTED=1']
                receipt['commands'].append(command)
                fault_code, fault_log = run_step(command, out / 'checker_negative.log', args.timeout)
                receipt['checker_detected_corruption'] = checker_detected(fault_code, fault_log, 'SYSTEM_MISMATCH')
                status = int(not receipt['checker_detected_corruption'])
        elif args.action == 'quant':
            from sim_v2.scripts.gen_quant_vectors import generate
            vectors = out / 'quant_vectors.mem'
            if not args.dry_run:
                receipt['fixture'] = generate(vectors, args.seed)
            commands = portable_commands(args, out, 'tb_quant_iverilog',
                ['sim_v2/uvm/common/sim_v2_math_pkg.sv', 'rtl_v2/output/pot_quantizer.v',
                 'sim_v2/tb/tb_quant_iverilog.sv'], ['-I.', '-Isim_v2/uvm/common'], [], vectors)
            for index, command in enumerate(commands):
                receipt['commands'].append(command)
                status, output = run_step(command, out / f'quant_{index}.log', args.timeout, args.dry_run)
                if status:
                    break
            if not args.dry_run and not status:
                status = int('SIM_V2_QUANT_PASS' not in output or 'SIM_V2_SV_ORACLE_PASS' not in output)
                receipt['counts'] = dict(re.findall(r'(accepted|received|reset_cancelled|stalls|full|cycles)=(\d+)', output))
            if args.check_checker and not args.dry_run and not status:
                command = commands[1] + ['+FAULT_EXPECTED=1']
                receipt['commands'].append(command)
                fault_code, fault_log = run_step(command, out / 'checker_negative.log', args.timeout)
                receipt['checker_detected_corruption'] = checker_detected(fault_code, fault_log, 'Mismatch vector=0')
                status = int(not receipt['checker_detected_corruption'])
        else:
            test, commands = uvm_commands(args, out)
            receipt['test'] = test
            for index, command in enumerate(commands):
                receipt['commands'].append(command)
                status, output = run_step(command, out / f'uvm_{index}.log', args.timeout, args.dry_run)
                if status:
                    break
            if not args.dry_run and not status:
                status = int(not require_uvm_pass(output, test == 'v2_system_model_selftest'))
                if status:
                    print('FAIL: simulator log lacks explicit pass marker and/or zero UVM_ERROR/FATAL summary', file=sys.stderr)
            receipt['simulation'] = test != 'v2_system_model_selftest'
        receipt['status'] = 'planned' if args.dry_run else ('passed' if status == 0 else 'tool_missing' if status == 2 else 'failed')
    except (FileNotFoundError, ValueError) as error:
        print(str(error), file=sys.stderr)
        receipt['status'], receipt['error'], status = 'tool_missing', str(error), 2
    finally:
        receipt['logs'] = [str(p.relative_to(out)) for p in sorted(out.glob('*.log'))]
        receipt['command_plan_sha256'] = hashlib.sha256(json.dumps(receipt['commands'], sort_keys=True).encode()).hexdigest()
        source_hashes = {}
        for directory in ('sim_v2', 'rtl_v2', 'rtl/dsp', 'tests/dsp', 'docs/spec_v2', 'scripts'):
            for path in sorted((ROOT / directory).rglob('*')):
                relative = path.relative_to(ROOT)
                if path.is_file() and not any(part in ('out', '__pycache__', 'work') for part in relative.parts):
                    source_hashes[str(relative)] = hashlib.sha256(path.read_bytes()).hexdigest()
        receipt['source_manifest_sha256'] = hashlib.sha256(json.dumps(source_hashes, sort_keys=True).encode()).hexdigest()
        (out / 'source_hashes.json').write_text(json.dumps(source_hashes, indent=2) + '\n')
        (out / 'summary.json').write_text(json.dumps(receipt, indent=2) + '\n')
        print(f'Summary: {out / "summary.json"}')
    return 0 if status == 0 else 2 if status == 2 else 1


if __name__ == '__main__':
    raise SystemExit(main())


