"""Generate private D1/2 RTL, the simulation harnesses and Vivado flow."""
from pathlib import Path as P
import os,re,subprocess
root=P(os.environ['ROOT'])
old=P(os.environ['OLD'])
here=P(__file__).resolve().parent
base=P.cwd()/'baseline'
base.mkdir()
subprocess.run(['bash',root/'v5/impl/prepare_rtl.sh',base],check=True)
rtl=base/'prepared_rtl'
subprocess.run(['patch','--batch','--fuzz=0','-i',here/'reload.patch','v5_system.sv'],cwd=rtl,check=True)
subprocess.run('sha256sum *.sv *.v >prepared.sha256',cwd=rtl,shell=True,check=True)
t=(root/'v5/impl/build.tcl').read_text()
t=t.replace('set impl [file dirname [file normalize [info script]]]','set impl [file join $::env(ROOT) v5 impl]')
t=t.replace('puts [exec bash [file join $impl prepare_rtl.sh] [pwd]]','puts [exec sha256sum --quiet -c ../rtl.sha256]')
t=t.replace('set_property verilog_define {V2_ACC_SNAPSHOT V2_ROW_ZERO_GATE} [current_fileset]','# Serial baseline, no CE gating.')
(base/'build.tcl').write_text(t)
# Adapt the same validated full J1 fixture to repeated 128 KiB reads.
tb=(old/'io_tb.sv').read_text().replace('[0:49999]','[0:199999]')
tb=tb.replace('integer wb,','integer copies,woff;\ninteger wb,')
tb=tb.replace('    if(dut.led_ready','''    copies={desc[129],desc[98:96]}==9 || {desc[129],desc[98:96]}==0 ? 40 : 5;
    if($test$plusargs("reuse")) copies=1;
    if(dut.led_ready''')
tb=tb.replace('    burst=int', '    woff=(wtr/2048/copies)*2048+wtr%2048;\n    burst=int')
tb=tb.replace('wtr+hit*2048','woff').replace('wtr!=wb-hit*2048','wtr!=wb*copies')
# Baseline measures one continuous command-to-done window, including all IA.
gate=tb[:tb.index('           if (is_ia!=ia_phase)')]+tb[tb.index('           @(negedge ck);',tb.index('           if (is_ia!=ia_phase)')):]
gate=gate.replace('   $toggle_reset();','').replace('   ia_phase=is_ia;','   ia_phase=0;')
(base/'board.sv').write_text(gate)
# Gate export retains the original V5 implementation except for the FAST MIG.
p=(old/'scripts/prepare5.py').read_text().split('tb=(ref/')[0]
# Physical optimization can rename the Q net without changing the monitored FF.
p=p.replace(r'\.Q\(issue_valid_reg_0\)',r'\.Q\(issue_valid(?:_reg_0)?\)')
(base/'export.py').write_text(p)
# No SAIF instrumentation in the RTL throughput sweeps.
tb=tb.replace('`include "ddr_io.svh"','string name,saif;')
tb=re.sub(r'wire \[4:0\] sched=.*?;', 'wire [4:0] sched=dut.system_i.state;',tb)
tb=tb.replace('dut.system_i.core.u_frontend.issue_valid_reg.Q','dut.system_i.core.issue_valid')
tb=tb.replace('dut.system_i.reorder.pack_', 'dut.system_i.pack_')
tb=tb[:tb.index('task automatic start_segment')]+tb[tb.index('initial begin\n #20000000000;'):]
tb=tb[:tb.index('        io_begin();')]+'''        counting=1;
        @(negedge ck);
        while(dut.done!==1) @(negedge ck);
        counting=0;
'''+tb[tb.index('      end\n    join'):]
tb=re.sub(r'^.*\$(?:set_gate_level_monitoring|set_toggle_region).*?\n','',tb,flags=re.M)
P('throughput.sv').write_text(tb)
