"""Instrument simulation copies only. Keep calibration and all original AXI/golden checks."""
from pathlib import Path
import sys
import ddr_io

def once(text, key, new):
    ddr_io.check(text.count(key)==1, key)
    return text.replace(key, new)

def build(fast, base):
    ddr_io.prepare(fast.parent/'tb_cal.sv', fast/'mig_for_v41.v')
    # Observe complete BL8 writes to the reserved output range at the memory
    # model commit, not AXI B. Every x8 device must finish the expected beats.
    model = (base/'ddr.sv').read_text()
    model = once(model,'    task memory_write;', '''    integer v41_commits = 0;
    task memory_write;''')
    key = '                    memory_write(bank, row, col, memory_data);'
    model = once(model, key, key+'''
                    if (burst_cntr==BL_MAX && {bank,row,col,3'b000}>=32'h00700000
                        && {bank,row,col,3'b000}<32'h00780000)
                        v41_commits = v41_commits+1;''')
    Path('ddr_block.sv').write_text(model)
    tb = Path('io_tb.sv').read_text()
    tb = once(tb, 'string saif;', '''string saif, tail_saif;
integer tail_cycles=0;
wire [7:0] committed;
for(genvar b=0;b<8;b++) begin: check_y
    assign committed[b] = (mem_rnk[0].gen_mem[b].u_comp_ddr3.v41_commits == yb);
end''')
    tb = once(tb,'    $readmemh("input.mem"', '''    if (!$value$plusargs("tail=%s",tail_saif)) $fatal(1,"tail SAIF");
    $readmemh("input.mem"''')
    tb = once(tb, '            io_sample("D");', '''            io_flush("job.counts");
            $toggle_report(saif,1.0e-9,sim_tb_top.dut);
            if (committed!==8'hff || io_tristate!=={88{1'b1}} || io_rd!==0) begin
                $toggle_reset();
                io_begin();
                $toggle_start();
                while (committed!==8'hff || io_tristate!=={88{1'b1}} || io_rd!==0) begin
                    @(negedge ck);
                    tail_cycles++;
                    if (tail_cycles>1024 || dut.error || !dut.calibrated) $fatal(1,"DDR tail failed %h",committed);
                end
                $toggle_stop();
                io_flush("tail.counts");
                $toggle_report(tail_saif,1.0e-9,sim_tb_top.dut);
            end
            $display("DDR_TAIL cycles=%0d commits_per_chip=%0d",tail_cycles,yb);''')
    tb = once(tb, '    repeat(1024) @(negedge ck);', '''    repeat(1024-tail_cycles) @(negedge ck);
    if (committed!==8'hff) $fatal(1,"unexpected output bursts");''')
    tb = once(tb,'    io_end();\n    $toggle_report(saif,1.0e-9,sim_tb_top.dut);','')
    tb = once(tb,'    if (cycles%1000==0) begin','''    if (cycles%10000==0) begin
        $display("PROGRESS cycles=%0d R=%0d W=%0d issued=%0d",cycles,reads,writes,issues);
        $fflush();
    end
    if (cycles%1000==0) begin''')
    # Keep the declarations ahead of all references in the procedural blocks.
    tb = once(tb,'`include "ddr_io.svh"\n','')
    tb = once(tb,'wire ck = dut.clk;', '`include "ddr_io.svh"\nwire ck = dut.clk;')
    Path('io_tb.sv').write_text(tb)

if __name__=='__main__':
    build(*map(Path,sys.argv[1:]))
