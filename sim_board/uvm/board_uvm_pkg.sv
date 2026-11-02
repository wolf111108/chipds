`timescale 1ns/1ps
package board_uvm_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    class board_item extends uvm_sequence_item;
        `uvm_object_utils(board_item)
        int kind,arg,line_number;
        bit [255:0] request,expected,mask;
        function new(string name="board_item");super.new(name);endfunction
    endclass
    class board_sample extends uvm_sequence_item;
        `uvm_object_utils(board_sample)
        logic [255:0] actual;
        bit [255:0] request,expected,mask;
        bit compare_expected;
        int line_number;
        function new(string name="board_sample");super.new(name);endfunction
    endclass
    typedef uvm_sequencer#(board_item) board_sequencer;
    class board_sequence extends uvm_sequence#(board_item);
        `uvm_object_utils(board_sequence)
        function new(string name="board_sequence");super.new(name);endfunction
        task body();
            string path;
            int fd,nread,line_number;
            board_item item;
            if(!$value$plusargs("TRAFFIC=%s",path))`uvm_fatal("INPUT","TRAFFIC plusarg is required")
            fd=$fopen(path,"r");if(!fd)`uvm_fatal("INPUT","cannot open traffic")
            line_number=0;
            while(!$feof(fd))begin
                item=board_item::type_id::create("item");
                nread=$fscanf(fd,"%d %d %h %h %h\n",item.kind,item.arg,item.request,item.expected,item.mask);
                if(nread!=5)`uvm_fatal("INPUT","malformed traffic record")
                line_number++;item.line_number=line_number;
                start_item(item);finish_item(item);
            end
            $fclose(fd);
        endtask
    endclass
    class board_driver extends uvm_driver#(board_item);
        `uvm_component_utils(board_driver)
        virtual board_host_if vif;
        uvm_analysis_port#(board_sample) observed;
        function new(string name,uvm_component parent);super.new(name,parent);observed=new("observed",this);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual board_host_if)::get(this,"","vif",vif))`uvm_fatal("CFG","missing board_host_if")
        endfunction
        function void publish(board_item item,bit compare_expected);
            board_sample sample;
            sample=board_sample::type_id::create("sample");
            sample.actual=vif.received;sample.request=item.request;sample.expected=item.expected;
            sample.mask=item.mask;sample.compare_expected=compare_expected;sample.line_number=item.line_number;
            observed.write(sample);
        endfunction
        task run_phase(uvm_phase phase);
            board_item item;
            int tries;
            vif.reset_bus(5);
            forever begin
                seq_item_port.get_next_item(item);
                case(item.kind)
                    0:begin vif.transfer(item.request);publish(item,1);end
                    1:begin
                        tries=0;
                        do begin
                            vif.transfer(item.request);tries++;
                            publish(item,!vif.received[96]);
                            if(vif.received[63:48]!=0)`uvm_fatal("POLL","protocol status error")
                            if(tries>item.arg)`uvm_fatal("POLL_TIMEOUT","NPU did not finish")
                            repeat(20)@(negedge vif.clk);
                        end while(vif.received[96]);
                    end
                    2:vif.reset_bus(item.arg);
                    3:repeat(item.arg)@(negedge vif.clk);
                    4:begin @(negedge vif.clk);vif.calibrated=item.arg!=0;end
                    5:begin @(negedge vif.clk);vif.fault_enable=item.arg!=0;vif.fault_addr=item.request[31:0];end
                    6:begin
                        vif.received_count=0;
                        for(int b=0;b<item.arg;b++)vif.send_byte(item.request[b*8 +: 8]);
                    end
                    7:begin @(negedge vif.clk);vif.rx_error=1;@(negedge vif.clk);vif.rx_error=0;end
                    default:`uvm_fatal("INPUT","unknown script operation")
                endcase
                seq_item_port.item_done();
            end
        endtask
    endclass
    class board_scoreboard extends uvm_subscriber#(board_sample);
        `uvm_component_utils(board_scoreboard)
        int frames=0,checked=0;
        byte unsigned sampled_op;
        int unsigned sampled_code;
        covergroup protocol_coverage;
            option.per_instance=1;
            opcode:coverpoint sampled_op {bins known[]={8'h81,8'h82,8'h83,8'h84,8'h85,8'h86};bins invalid=default;}
            status:coverpoint sampled_code {bins codes[]={[0:6]};}
        endgroup
        function new(string name,uvm_component parent);super.new(name,parent);protocol_coverage=new();endfunction
        function automatic bit [15:0] crc_frame(bit[255:0] frame);
            bit[15:0] crc=16'hffff;
            for(int b=2;b<30;b++)begin
                crc=crc^{frame[b*8 +: 8],8'd0};
                for(int bitn=0;bitn<8;bitn++)crc=crc[15]?(crc<<1)^16'h1021:crc<<1;
            end
            return crc;
        endfunction
        function void write(board_sample t);
            frames++;
            if($isunknown(t.actual) || t.actual[255:240]!==crc_frame(t.actual))
                `uvm_error("BOARD_MISMATCH",$sformatf("CRC/unknown response at line %0d",t.line_number))
            if(t.actual[15:0]!==16'ha55a || t.actual[23:16]!==8'd1 ||
               t.actual[31:24]!==(t.request[31:24]|8'h80) || t.actual[47:32]!==t.request[47:32] ||
               t.actual[95:64]!==t.request[95:64])
                `uvm_error("BOARD_MISMATCH",$sformatf("identity at line %0d",t.line_number))
            if(t.compare_expected)begin
                checked++;
                if((t.actual&t.mask)!==(t.expected&t.mask))
                    `uvm_error("BOARD_MISMATCH",$sformatf("line=%0d got=%064h expected=%064h",t.line_number,t.actual,t.expected))
            end
            sampled_op=t.actual[31:24];sampled_code=t.actual[63:48];protocol_coverage.sample();
        endfunction
    endclass
    class board_test extends uvm_test;
        `uvm_component_utils(board_test)
        board_sequencer sequencer;
        board_driver driver;
        board_scoreboard scoreboard;
        virtual board_host_if vif;
        function new(string name,uvm_component parent);super.new(name,parent);endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sequencer=board_sequencer::type_id::create("sequencer",this);
            driver=board_driver::type_id::create("driver",this);
            scoreboard=board_scoreboard::type_id::create("scoreboard",this);
            if(!uvm_config_db#(virtual board_host_if)::get(this,"","vif",vif))`uvm_fatal("CFG","missing interface")
        endfunction
        function void connect_phase(uvm_phase phase);
            driver.seq_item_port.connect(sequencer.seq_item_export);
            driver.observed.connect(scoreboard.analysis_export);
        endfunction
        task run_phase(uvm_phase phase);
            board_sequence sequence_h;
            phase.raise_objection(this);
            sequence_h=board_sequence::type_id::create("sequence_h");
            sequence_h.start(sequencer);
            repeat(10)@(negedge vif.clk);
            phase.drop_objection(this);
        endtask
        function void check_phase(uvm_phase phase);
            if(vif.npu_busy || vif.memory_outstanding!=0 ||
               vif.memory_accepted!=vif.memory_responded+vif.memory_cancelled)
                `uvm_error("ACCOUNTING","end-of-test transaction conservation failed")
            if(scoreboard.checked==0)`uvm_error("EMPTY_TEST","no expected responses checked")
        endfunction
        function void report_phase(uvm_phase phase);
            uvm_report_server server=uvm_report_server::get_server();
            if(server.get_severity_count(UVM_ERROR)==0 && server.get_severity_count(UVM_FATAL)==0)
                `uvm_info("UVM_BOARD_PASS",$sformatf("frames=%0d checked=%0d",scoreboard.frames,scoreboard.checked),UVM_NONE)
        endfunction
    endclass
endpackage
