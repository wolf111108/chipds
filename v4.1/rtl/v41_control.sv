// Receive one V3.1-format job at a time. 1 Mbaud 8N1 at 200 MHz.
// Packet = A5, 20 bytes (low byte first), XOR of the 20 bytes.
// The host must wait for ready between jobs. Reset after a protocol error.
module v41_control #(parameter integer CLKS_PER_BIT=200) (
    input wire clk, rst, uart_rxd,
    output reg [159:0] descriptor,
    output reg cmd_valid,
    input wire cmd_ready, busy, done, error,
    output wire led_ready, led_busy,
    output reg led_done, led_error
);
    wire [7:0] data;
    wire data_valid, frame_error;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) rx (
        .clk(clk),.rst(rst),.rx(uart_rxd),.data(data),
        .data_valid(data_valid),.frame_error(frame_error)
    );
    reg [4:0] count;
    reg [7:0] checksum;
    assign led_ready = !rst && cmd_ready && !cmd_valid && !led_error && count==0;
    assign led_busy = !rst && (busy || cmd_valid);
    always @(posedge clk) begin
        if (rst) begin
            count <= 0;
            checksum <= 0;
            cmd_valid <= 0;
            led_done <= 0;
            led_error <= 0;
        end else begin
            if (cmd_valid && cmd_ready) cmd_valid <= 0;
            if (done) led_done <= 1;
            if (error || frame_error) led_error <= 1;
            if (data_valid && !led_error) begin
                if (!cmd_ready || cmd_valid) led_error <= 1;
                else if (count==0) begin
                    if (data==8'ha5) begin
                        count <= 1;
                        checksum <= 0;
                        led_done <= 0;
                    end
                end else if (count<=20) begin
                    descriptor <= {data,descriptor[159:8]};
                    checksum <= checksum ^ data;
                    count <= count + 1'b1;
                end else begin
                    count <= 0;
                    if (checksum==data && descriptor[159:145]==0) cmd_valid <= 1;
                    else led_error <= 1;
                end
            end
        end
    end
endmodule
