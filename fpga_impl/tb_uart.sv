`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// UART Module Testbench
// Tests UART transmission and reception
////////////////////////////////////////////////////////////////////////////////

module tb_uart();
    
    // Parameters
    parameter CLOCK_FREQ = 100_000_000;
    parameter BAUD_RATE = 115200;
    parameter BIT_TIME = (1000000000 / BAUD_RATE);  // ns per bit
    
    // Signals
    reg clk;
    reg reset;
    reg rx;
    wire tx;
    wire [7:0] rx_data;
    wire rx_valid;
    reg rx_ready;
    reg [7:0] tx_data;
    reg tx_valid;
    wire tx_ready;
    
    // DUT
    uart #(
        .CLOCK_FREQ(CLOCK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .clk(clk),
        .reset(reset),
        .rx(rx),
        .tx(tx),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready)
    );
    
    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    
    // UART transmit task
    task send_uart_byte;
        input [7:0] data;
        integer i;
        begin
            $display("[%t] Sending byte: 0x%02h", $time, data);
            
            // Start bit
            rx = 0;
            #(BIT_TIME);
            
            // Data bits (LSB first)
            for (i = 0; i < 8; i = i + 1) begin
                rx = data[i];
                #(BIT_TIME);
            end
            
            // Stop bit
            rx = 1;
            #(BIT_TIME * 2);
        end
    endtask
    
    // Test sequence
    initial begin
        $display("UART Test Starting...");
        
        // Initialize
        reset = 1;
        rx = 1;  // Idle high
        rx_ready = 1;
        tx_data = 0;
        tx_valid = 0;
        
        #100;
        reset = 0;
        #100;
        
        // Test RX
        $display("Testing UART Reception...");
        send_uart_byte(8'h55);  // Test pattern
        #(BIT_TIME * 5);
        
        send_uart_byte(8'hAA);  // Another test pattern
        #(BIT_TIME * 5);
        
        send_uart_byte(8'h00);  // Zero
        #(BIT_TIME * 5);
        
        send_uart_byte(8'hFF);  // Max value
        #(BIT_TIME * 5);
        
        // Test TX
        $display("Testing UART Transmission...");
        wait (tx_ready == 1);
        
        tx_data = 8'h42;  // 'B'
        tx_valid = 1;
        #10;
        tx_valid = 0;
        
        wait (tx_ready == 1);
        #(BIT_TIME * 15);
        
        tx_data = 8'h43;  // 'C'
        tx_valid = 1;
        #10;
        tx_valid = 0;
        
        wait (tx_ready == 1);
        #(BIT_TIME * 15);
        
        $display("UART Test Complete");
        $finish;
    end
    
    // Monitor received data
    always @(posedge clk) begin
        if (rx_valid && rx_ready) begin
            $display("[%t] Received: 0x%02h", $time, rx_data);
        end
    end

endmodule
