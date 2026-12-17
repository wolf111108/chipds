"""Compare actual memory hierarchy watts on three short windows, if MIG calibrates."""
import json
import os
from pathlib import Path
import re
import tempfile

from measure import base, src, dcp, execute, get_power, check

# Reuse the UART and pin-level bench. Each window gets its own process/SAIF.
# Full-gate MIG optimizes out the five low address bits and constant responses.
bench = (base/'tb.sv').read_text()
# VCS requires mode to be declared before the initial block reads it.
bench = (bench[:bench.index('always @(posedge ck) if(counting)')]
         + 'string mode;\n' + bench[bench.index('initial begin\n    #20000000000;'):])
bench = bench[:bench.index('    fork\n')] + """    if (!$value$plusargs("mode=%s",mode)) $fatal(1,"mode");
    if (mode!="idle") begin
        checksum=0;
        send_byte(8'ha5);
        for(i0=0;i0<20;i0=i0+1) begin
            send_byte(desc[8*i0+:8]);
            checksum=checksum^desc[8*i0+:8];
        end
        send_byte(checksum);
        if (mode=="read") wait (dut.rvalid && dut.rready);
        else wait (dut.wvalid && dut.wready);
    end
    @(negedge ck);
    $toggle_start();
    repeat (mode=="idle" ? 1000 : (mode=="read" ? 512 : 128)) begin
        @(posedge ck);
        cycles=cycles+1;
        if (dut.led_error!==0 || dut.calibrated!==1) $fatal(1,"DUT error");
        if (dut.rvalid && dut.rready) begin
            reads=reads+1;
        end
        if (dut.wvalid && dut.wready) begin
            if (dut.wdata!==gold[writes]) $fatal(1,"probe W mismatch");
            writes=writes+1;
        end
        @(negedge ck);
    end
    $toggle_stop();
    if ((mode=="read" && reads==0) || (mode=="write" && writes==0) ||
        (mode=="idle" && reads+writes!=0)) $fatal(1,"no target activity");
    $toggle_report(saif,1.0e-9,sim_tb_top.dut);
    $display("PROBE_PASS %0d %0d %0d",cycles,reads,writes);
    $finish;
end
// Track accepted addresses throughout, including transactions during UART stop.
integer seen=0, slot;
always @(posedge ck) if (dut.calibrated && dut.aresetn) begin
    if (dut.arvalid && dut.arready) begin
        slot=({dut.araddr[31:5],5'd0}>=desc[63:32]) ?
            wb+(({dut.araddr[31:5],5'd0}-desc[63:32])>>6) :
            (({dut.araddr[31:5],5'd0}-desc[31:0])>>6);
        for(j0=0;j0<=dut.arlen;j0=j0+1) indexq[rq+j0]=slot+j0;
        rq=rq+dut.arlen+1;
    end
    if(dut.rvalid && dut.rready) begin
        if(dut.rdata!==lines[indexq[seen]]) $fatal(1,"probe read mismatch");
        seen=seen+1;
    end
end
endmodule
"""
# QKV K=256 uses a common descriptor in both probes.
job=base/'qkv_proj256'
folder=base/'validation'
folder.mkdir(exist_ok=True)
(folder/'probe.sv').write_text(bench)
results={}
for model in ('full','mixed'):
    path=folder/model
    path.mkdir(exist_ok=True)
    x=Path(os.environ['X'])
    m=Path(os.environ['M'])
    u=m/'user_design/rtl'
    libs=[str(f) for n in ('phy_control','phaser_in','phaser_out','in_fifo','out_fifo','iserdese2','oserdese2')
          for f in (x/'../../secureip'/n).glob('*.vp')]
    mig=[u/'mig_j1.v',u/'mig_j1_mig_sim.v',*u.glob('*/*.v')] if model=='mixed' else []
    execute(['vcs','-full64','-sverilog','-timescale=1ns/1ps','-j4','-top','sim_tb_top','-top','glbl',
             '+define+x4Gb+sg107E+x8','+incdir+'+str(base),*libs,'-y',x/'unisims','-y',x/'unimacro',
             '-y',x/'retarget','+libext+.v',*mig,m/'example_design/sim/wiredly.v',base/'ddr.sv',
             base/(model+'.v'),folder/'probe.sv'],path,'compile.log',1800)
    for mode in ('idle','read','write'):
        wd=path/mode
        wd.mkdir(exist_ok=True)
        for f in ('input.mem','gold.mem'):
            (wd/f).symlink_to(job/f)
        scratch=Path(tempfile.mkdtemp(dir='/dev/shm',prefix='v41_probe_'))
        saif=scratch/'probe.saif'
        log=execute([path/'simv',*(job/'args').read_text().split(),'+mode='+mode,'+saif='+str(saif)],
                    wd,'vcs.log',3600)
        counts=re.search(r'PROBE_PASS (\d+) (\d+) (\d+)',log)
        check(counts and 'ERROR:' not in log and 'Fatal:' not in log,'failed '+model+'/'+mode)
        cycles,reads,writes=map(int,counts.groups())
        with saif.open() as f:
            header=f.read(2048)
        check('TIMESCALE' in header and re.search(r'TIMESCALE\s+1\s+ns',header) and
              float(re.search(r'\(DURATION\s+([\d.]+)',header)[1])==cycles*5,'bad probe duration')
        execute(['vivado','-mode','batch','-source',src/'power.tcl','-tclargs',dcp,saif],wd,'power.log',7200)
        row=get_power(wd,scratch/'activity.rpt')
        row.update(cycles=cycles,reads=reads,writes=writes)
        (wd/'result.json').write_text(json.dumps(row,indent=2))
        pair=results.setdefault(mode,{})
        pair[model]=row
        if model=='mixed':
            ref=pair['full']
            pair['beats_equal']=(reads,writes)==(ref['reads'],ref['writes'])
            if pair['beats_equal']:
                pair['memory_difference_pct']=100*(row['memory_w']/ref['memory_w']-1)
        (folder/'validation.json').write_text(json.dumps(results,indent=2))
        saif.unlink()
        (scratch/'activity.rpt').unlink()
        scratch.rmdir()

