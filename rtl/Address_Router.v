module Address_Router(
    input clk,
    input rst_n,
    input [`EDD_LAYER*`t-1:0] effective_addr_in,
    input [`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0] Zero_counter_in,
    input D_left_most,
    input poping,
    input freezing,
    input EDA_FIFO_loading,                   

    output [`EDD_LAYER-1:0] effective_addr_out
    );
    
    // Latency of the address router is 1 clk
    // layer1 address Router
    reg [`EDD_LAYER*`t-1:0] effective_addr_layer1;
    
    wire [`EDD_LAYER-1:0] Dlmost_effective_addr;
    assign Dlmost_effective_addr = ( D_left_most ) ? `EDD_LAYER'd0 : effective_addr_in[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER];


    always@(*) begin
        if(Zero_counter_in[0*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[1*`EDD_LAYER-1: 0*`EDD_LAYER] = effective_addr_in[2*`EDD_LAYER-1: 1*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[1*`EDD_LAYER-1: 0*`EDD_LAYER] = effective_addr_in[1*`EDD_LAYER-1: 0*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[1*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[2*`EDD_LAYER-1: 1*`EDD_LAYER] = effective_addr_in[3*`EDD_LAYER-1: 2*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[2*`EDD_LAYER-1: 1*`EDD_LAYER] = effective_addr_in[2*`EDD_LAYER-1: 1*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[2*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[3*`EDD_LAYER-1: 2*`EDD_LAYER] = effective_addr_in[4*`EDD_LAYER-1: 3*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[3*`EDD_LAYER-1: 2*`EDD_LAYER] = effective_addr_in[3*`EDD_LAYER-1: 2*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[3*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[4*`EDD_LAYER-1: 3*`EDD_LAYER] = effective_addr_in[5*`EDD_LAYER-1: 4*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[4*`EDD_LAYER-1: 3*`EDD_LAYER] = effective_addr_in[4*`EDD_LAYER-1: 3*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[4*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[5*`EDD_LAYER-1: 4*`EDD_LAYER] = effective_addr_in[6*`EDD_LAYER-1: 5*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[5*`EDD_LAYER-1: 4*`EDD_LAYER] = effective_addr_in[5*`EDD_LAYER-1: 4*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[5*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[6*`EDD_LAYER-1: 5*`EDD_LAYER] = effective_addr_in[7*`EDD_LAYER-1: 6*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[6*`EDD_LAYER-1: 5*`EDD_LAYER] = effective_addr_in[6*`EDD_LAYER-1: 5*`EDD_LAYER];
        end
    end

    always@(*) begin
        if(Zero_counter_in[6*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[7*`EDD_LAYER-1: 6*`EDD_LAYER] = effective_addr_in[8*`EDD_LAYER-1: 7*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[7*`EDD_LAYER-1: 6*`EDD_LAYER] = effective_addr_in[7*`EDD_LAYER-1: 6*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[7*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[8*`EDD_LAYER-1: 7*`EDD_LAYER] = effective_addr_in[9*`EDD_LAYER-1: 8*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[8*`EDD_LAYER-1: 7*`EDD_LAYER] = effective_addr_in[8*`EDD_LAYER-1: 7*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[8*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[9*`EDD_LAYER-1: 8*`EDD_LAYER] = effective_addr_in[10*`EDD_LAYER-1: 9*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[9*`EDD_LAYER-1: 8*`EDD_LAYER] = effective_addr_in[9*`EDD_LAYER-1: 8*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[9*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[10*`EDD_LAYER-1: 9*`EDD_LAYER] = effective_addr_in[11*`EDD_LAYER-1: 10*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[10*`EDD_LAYER-1: 9*`EDD_LAYER] = effective_addr_in[10*`EDD_LAYER-1: 9*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[10*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[11*`EDD_LAYER-1: 10*`EDD_LAYER] = effective_addr_in[12*`EDD_LAYER-1: 11*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[11*`EDD_LAYER-1: 10*`EDD_LAYER] = effective_addr_in[11*`EDD_LAYER-1: 10*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[11*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[12*`EDD_LAYER-1: 11*`EDD_LAYER] = effective_addr_in[13*`EDD_LAYER-1: 12*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[12*`EDD_LAYER-1: 11*`EDD_LAYER] = effective_addr_in[12*`EDD_LAYER-1: 11*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[12*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[13*`EDD_LAYER-1: 12*`EDD_LAYER] = effective_addr_in[14*`EDD_LAYER-1: 13*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[13*`EDD_LAYER-1: 12*`EDD_LAYER] = effective_addr_in[13*`EDD_LAYER-1: 12*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[13*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[14*`EDD_LAYER-1: 13*`EDD_LAYER] = effective_addr_in[15*`EDD_LAYER-1: 14*`EDD_LAYER];
        end
        else begin
            effective_addr_layer1[14*`EDD_LAYER-1: 13*`EDD_LAYER] = effective_addr_in[14*`EDD_LAYER-1: 13*`EDD_LAYER];
        end
    end
    always@(*) begin
        if(Zero_counter_in[14*`EDD_LAYER] == 1'b1) begin
            effective_addr_layer1[15*`EDD_LAYER-1: 14*`EDD_LAYER] = Dlmost_effective_addr;
        end
        else begin
            effective_addr_layer1[15*`EDD_LAYER-1: 14*`EDD_LAYER] = effective_addr_in[15*`EDD_LAYER-1: 14*`EDD_LAYER];
        end
    end

    // left-most addr
    always @(*) begin
        effective_addr_layer1[16*`EDD_LAYER-1: 15*`EDD_LAYER] = (Zero_counter_in[14*`EDD_LAYER] == 1'b1) ? `EDD_LAYER'd0 : Dlmost_effective_addr;
    end

    // layer2 address Router
    reg [`EDD_LAYER*`t-1:0] effective_addr_layer2;
    
    genvar i;
    generate
    for (i=0; i<`t-2;i=i+1) begin: layer2_generation

    always@(*) begin
        if(Zero_counter_in[(i+2-1)*`EDD_LAYER + 1] == 1'b1) begin
            effective_addr_layer2[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer1[(i+3)*`EDD_LAYER-1: (i+2)*`EDD_LAYER];
        end
        else begin
            effective_addr_layer2[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer1[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER];
        end
    end

    end
    endgenerate

    // left-most addr

    always @(*) begin
        effective_addr_layer2[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER] = (Zero_counter_in[(`t-2)*`EDD_LAYER + 1] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer1[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER];
        effective_addr_layer2[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER] = (Zero_counter_in[(`t-3)*`EDD_LAYER + 1] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer1[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER];
    end

    // layer3 address Router
    reg [`EDD_LAYER*`t-1:0] effective_addr_layer3;
    

    generate
    for (i=0; i<`t-4;i=i+1) begin: layer3_generation

    always@(*) begin
        if(Zero_counter_in[(i+4-1)*`EDD_LAYER + 2] == 1'b1) begin
            effective_addr_layer3[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer2[(i+5)*`EDD_LAYER-1: (i+4)*`EDD_LAYER];
        end
        else begin
            effective_addr_layer3[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer2[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER];
        end
    end

    end
    endgenerate

    // left-most addr

    always @(*) begin
        effective_addr_layer3[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER] = (Zero_counter_in[(`t-2)*`EDD_LAYER + 2] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer2[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER];
        effective_addr_layer3[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER] = (Zero_counter_in[(`t-3)*`EDD_LAYER + 2] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer2[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER];
        effective_addr_layer3[(`t-2)*`EDD_LAYER-1: (`t-3)*`EDD_LAYER] = (Zero_counter_in[(`t-4)*`EDD_LAYER + 2] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer2[(`t-2)*`EDD_LAYER-1: (`t-3)*`EDD_LAYER];
        effective_addr_layer3[(`t-3)*`EDD_LAYER-1: (`t-4)*`EDD_LAYER] = (Zero_counter_in[(`t-5)*`EDD_LAYER + 2] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer2[(`t-3)*`EDD_LAYER-1: (`t-4)*`EDD_LAYER];
    end

    // layer4 address Router
    reg [`EDD_LAYER*`t-1:0] effective_addr_layer4;
    
    generate
    for (i=0; i<`t-8;i=i+1) begin: layer4_generation

    always@(*) begin
        if(Zero_counter_in[(i+8-1)*`EDD_LAYER + 3] == 1'b1) begin
            effective_addr_layer4[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer3[(i+9)*`EDD_LAYER-1: (i+8)*`EDD_LAYER];
        end
        else begin
            effective_addr_layer4[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER] = effective_addr_layer3[(i+1)*`EDD_LAYER-1: i*`EDD_LAYER];
        end
    end

    end
    endgenerate

    // left-most addr
    //

    always@(*) begin
        effective_addr_layer4[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER] = (Zero_counter_in[(`t-2)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[`t*`EDD_LAYER-1: (`t-1)*`EDD_LAYER];
        effective_addr_layer4[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER] = (Zero_counter_in[(`t-3)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-1)*`EDD_LAYER-1: (`t-2)*`EDD_LAYER];
        effective_addr_layer4[(`t-2)*`EDD_LAYER-1: (`t-3)*`EDD_LAYER] = (Zero_counter_in[(`t-4)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-2)*`EDD_LAYER-1: (`t-3)*`EDD_LAYER];
        effective_addr_layer4[(`t-3)*`EDD_LAYER-1: (`t-4)*`EDD_LAYER] = (Zero_counter_in[(`t-5)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-3)*`EDD_LAYER-1: (`t-4)*`EDD_LAYER];
        effective_addr_layer4[(`t-4)*`EDD_LAYER-1: (`t-5)*`EDD_LAYER] = (Zero_counter_in[(`t-6)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-4)*`EDD_LAYER-1: (`t-5)*`EDD_LAYER];
        effective_addr_layer4[(`t-5)*`EDD_LAYER-1: (`t-6)*`EDD_LAYER] = (Zero_counter_in[(`t-7)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-5)*`EDD_LAYER-1: (`t-6)*`EDD_LAYER];
        effective_addr_layer4[(`t-6)*`EDD_LAYER-1: (`t-7)*`EDD_LAYER] = (Zero_counter_in[(`t-8)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-6)*`EDD_LAYER-1: (`t-7)*`EDD_LAYER];
        effective_addr_layer4[(`t-7)*`EDD_LAYER-1: (`t-8)*`EDD_LAYER] = (Zero_counter_in[(`t-9)*`EDD_LAYER + 3] == 1'b1) ? `EDD_LAYER'd0 : effective_addr_layer3[(`t-7)*`EDD_LAYER-1: (`t-8)*`EDD_LAYER];
    end


    // effective address FIFO    
    reg [`EDD_LAYER*`t-1:0] effective_addr_FIFO;
    
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            effective_addr_FIFO <= 64'd0;
        end
        else begin
            if(EDA_FIFO_loading) begin
                effective_addr_FIFO <= effective_addr_layer4;
            end
            else if(freezing) begin
                effective_addr_FIFO <= effective_addr_FIFO;
            end
            else if(poping) begin
                effective_addr_FIFO[`EDD_LAYER*1-1:`EDD_LAYER*0] <= effective_addr_FIFO[`EDD_LAYER*2-1:`EDD_LAYER*1];
                effective_addr_FIFO[`EDD_LAYER*2-1:`EDD_LAYER*1] <= effective_addr_FIFO[`EDD_LAYER*3-1:`EDD_LAYER*2];
                effective_addr_FIFO[`EDD_LAYER*3-1:`EDD_LAYER*2] <= effective_addr_FIFO[`EDD_LAYER*4-1:`EDD_LAYER*3];
                effective_addr_FIFO[`EDD_LAYER*4-1:`EDD_LAYER*3] <= effective_addr_FIFO[`EDD_LAYER*5-1:`EDD_LAYER*4];
                effective_addr_FIFO[`EDD_LAYER*5-1:`EDD_LAYER*4] <= effective_addr_FIFO[`EDD_LAYER*6-1:`EDD_LAYER*5];
                effective_addr_FIFO[`EDD_LAYER*6-1:`EDD_LAYER*5] <= effective_addr_FIFO[`EDD_LAYER*7-1:`EDD_LAYER*6];
                effective_addr_FIFO[`EDD_LAYER*7-1:`EDD_LAYER*6] <= effective_addr_FIFO[`EDD_LAYER*8-1:`EDD_LAYER*7];
                effective_addr_FIFO[`EDD_LAYER*8-1:`EDD_LAYER*7] <= effective_addr_FIFO[`EDD_LAYER*9-1:`EDD_LAYER*8];
                effective_addr_FIFO[`EDD_LAYER*9-1:`EDD_LAYER*8] <= effective_addr_FIFO[`EDD_LAYER*10-1:`EDD_LAYER*9];
                effective_addr_FIFO[`EDD_LAYER*10-1:`EDD_LAYER*9] <= effective_addr_FIFO[`EDD_LAYER*11-1:`EDD_LAYER*10];
                effective_addr_FIFO[`EDD_LAYER*11-1:`EDD_LAYER*10] <= effective_addr_FIFO[`EDD_LAYER*12-1:`EDD_LAYER*11];
                effective_addr_FIFO[`EDD_LAYER*12-1:`EDD_LAYER*11] <= effective_addr_FIFO[`EDD_LAYER*13-1:`EDD_LAYER*12];
                effective_addr_FIFO[`EDD_LAYER*13-1:`EDD_LAYER*12] <= effective_addr_FIFO[`EDD_LAYER*14-1:`EDD_LAYER*13];
                effective_addr_FIFO[`EDD_LAYER*14-1:`EDD_LAYER*13] <= effective_addr_FIFO[`EDD_LAYER*15-1:`EDD_LAYER*14];
                effective_addr_FIFO[`EDD_LAYER*15-1:`EDD_LAYER*14] <= effective_addr_FIFO[`EDD_LAYER*16-1:`EDD_LAYER*15];
            end
            else begin
                effective_addr_FIFO <= effective_addr_FIFO;
            end
        end
    end

    assign effective_addr_out = effective_addr_FIFO[`EDD_LAYER*1-1:`EDD_LAYER*0];

endmodule

