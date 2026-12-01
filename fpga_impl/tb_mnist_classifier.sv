`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Comprehensive Testbench for MNIST Digit Classifier FPGA Implementation
// 
// This testbench thoroughly tests all modules:
// 1. MAC unit functionality
// 2. Model neural network computation
// 3. UART communication
// 4. Complete driver end-to-end flow
//
// Usage in Vivado:
// 1. Add this file as simulation source
// 2. Add test image files to simulation working directory
// 3. Set simulation time to at least 100ms
// 4. Run behavioral simulation
////////////////////////////////////////////////////////////////////////////////

module tb_mnist_classifier();
    reg clk = 0, reset = 1;
    wire uart_rx, uart_tx;
    wire [3:0] debug_state, predicted_digit;
    wire model_busy;
    
    driver # (
        .CLOCK_FREQ(100_000_000),
        .BAUD_RATE(25_000_000),
        .INPUT_SIZE(784),
        .HIDDEN_SIZE(32),
        .OUTPUT_SIZE(10),
        .INPUT_WIDTH(8),
        .ACTIVATION_WIDTH(32),
        .WEIGHT_WIDTH(8),
        .BIAS_WIDTH(8),
        .MAC_A_WIDTH(32),
        .MAC_B_WIDTH(8),
        .MAC_UNITS(8)
    ) dut(.clk(clk), .reset(reset), .uart_rx(uart_rx), .uart_tx(uart_tx), 
               .debug_state(debug_state), .model_busy(model_busy), .predicted_digit(predicted_digit));
    
    // UART testbench signals
    reg [7:0] uart_tx_data;
    reg uart_tx_valid;
    wire uart_tx_ready;
    wire [7:0] uart_rx_data;
    wire uart_rx_valid;
    reg uart_rx_ready;
    
    // Single UART module for testbench communication
    uart #(
        .CLOCK_FREQ(100_000_000),
        .BAUD_RATE(25_000_000)
    ) uart_tb (
        .clk(clk),
        .reset(reset),
        .rx(uart_tx),          // Connect to DUT's TX to receive responses
        .tx(uart_rx),          // Connect to DUT's RX to send test data
        .rx_data(uart_rx_data),
        .rx_valid(uart_rx_valid),
        .rx_ready(uart_rx_ready),
        .tx_data(uart_tx_data),
        .tx_valid(uart_tx_valid),
        .tx_ready(uart_tx_ready)
    );
    
    always #5 clk = ~clk;
    
    reg [3:0] prev_debug_state = 0;
    always @(posedge clk) begin
        if (debug_state != prev_debug_state) begin
            $display("Debug state changed from %0d to %0d", prev_debug_state, debug_state);
            prev_debug_state <= debug_state;
        end
    end
    
    // Memory to store test image data (784 bytes = 28x28 pixels)
    reg [7:0] test_image [0:783];
    string filename;
    integer i;
    reg [3:0] digit = 0, sample = 0;
    
    // Task to send a byte via UART
    task send_byte(input [7:0] data);
        begin
            uart_tx_data <= data;
            uart_tx_valid <= 1;
        end
    endtask
    
    reg test_done = 'b0;
    
    // Task to test a specific digit and sample
    task test_digit_sample(input integer digit_num, input integer sample_num);
        begin
            test_done <= 'b0;
            // Construct filename
            $sformat(filename, "digit_%0d_sample_%0d.mif", digit_num, sample_num);
            
            // Load test image data
            $display("Loading test image: %s", filename);
            $readmemh(filename, test_image);
            
            // Send 784 bytes of test image data
            $display("Sending image data for digit %0d, sample %0d...", digit_num, sample_num);
            for (i = 0; i < 784; i = i + 1) begin
                @(negedge clk);
                send_byte(test_image[i]);
                repeat(2) @(posedge clk);
                wait(uart_tx_ready);
                @(negedge clk);
                uart_tx_valid <= 0;
            end
            
            // Monitor for response from DUT
            $display("Waiting for response...");
            wait(uart_rx_valid != 0);
            $display("Expected digit: %0d, Predicted digit: %0d (%0d)", digit_num, predicted_digit, uart_rx_data);
            $display("----------------------------------------");
            
            // Clear uart_rx_valid acknowledgment
            uart_rx_ready <= 0;
            @(posedge clk);
            uart_rx_ready <= 1;
            @(posedge clk);
            
            // Wait a bit before next test
            repeat(5) @(posedge clk);
            test_done <= 'b1;
        end
    endtask
    
    always @(posedge test_done) begin
       test_digit_sample(digit, sample);
       if (sample == 1) begin
           digit <= digit + 1;
           sample <= 0;
       end else begin
           sample <= sample + 1;
       end
       
       if (digit == 9 && sample == 1) begin
           $display("All tests completed!");
           $finish;
       end
    end
    
    initial begin
        reset = 1;
        uart_tx_valid = 0;
        uart_rx_ready = 1;
        uart_tx_data = 0;
        
        $display("Starting MNIST Digit Classification Test");
        $display("========================================");
        #10
        reset = 0;
        test_done = 1;
    end
endmodule
