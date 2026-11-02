`timescale 1ns/1ps
`ifndef DIV_USE_IP
`define DIV_USE_IP 0
`endif
module tb_divider;
    reg clk=0;always #5 clk=~clk;
    reg rst=1,in_valid=0,out_ready=0;
    wire in_ready,out_valid,divzero;
    reg [47:0] numerator=0,denominator=0;
    wire [47:0] quotient,remainder;
    npu_divider #(.USE_IP(`DIV_USE_IP)) dut(.clk(clk),.rst(rst),.in_valid(in_valid),.in_ready(in_ready),
        .numerator(numerator),.denominator(denominator),.out_valid(out_valid),.out_ready(out_ready),
        .quotient(quotient),.remainder(remainder),.divzero(divzero));
    rv_check #(.WIDTH(97)) hold(.clk(clk),.rst(rst),.valid(out_valid),.ready(out_ready),.payload({divzero,quotient,remainder}));
    string path;
    integer fd,nscan,n=0,zero_expected,t;
    reg [47:0] eq,er;
    initial begin
        if(!$value$plusargs("VECTORS=%s",path)) $fatal(1,"VECTORS required");
        fd=$fopen(path,"r");if(!fd)$fatal(1,"open divider vectors failed");
        repeat(5)@(negedge clk);rst=0;
        while(!$feof(fd)) begin
            nscan=$fscanf(fd,"%h %h %h %h %d\n",numerator,denominator,eq,er,zero_expected);
            if(nscan!=5)$fatal(1,"bad divider vector");
            in_valid=1;do @(posedge clk);while(!in_ready);
            @(negedge clk);in_valid=0;t=0;
            while(!out_valid)begin @(negedge clk);t=t+1;if(t>80)$fatal(1,"DIV_TIMEOUT");end
            repeat(n%7+1)@(negedge clk);
            if(quotient!==eq || remainder!==er || divzero!==1'(zero_expected))
                $fatal(1,"DIV_MISMATCH a=%h b=%h q=%h/%h r=%h/%h",numerator,denominator,quotient,eq,remainder,er);
            out_ready=1;@(negedge clk);out_ready=0;n=n+1;
        end
        // Reset an active operation then reject any phantom completion.
        numerator=48'hffffffffffff;denominator=7;in_valid=1;
        @(negedge clk);in_valid=0;repeat(10)@(negedge clk);rst=1;
        repeat(3)@(negedge clk);rst=0;repeat(70)begin @(negedge clk);if(out_valid)$fatal(1,"DIV_RESET ghost result");end
        $display("DIVIDER_PASS vectors=%0d reset_cancel=1",n);$finish;
    end
    initial begin #2000000;$fatal(1,"DIV_GLOBAL_TIMEOUT");end
endmodule
