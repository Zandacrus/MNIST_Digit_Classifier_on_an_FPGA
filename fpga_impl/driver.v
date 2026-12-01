module driver #(
    // UART Configuration - Adjust baud rate as needed for your application
    parameter CLOCK_FREQ = 100_000_000,     // 100MHz for Basys3 FPGA
    parameter BAUD_RATE = 115200,           // Common rates: 9600, 115200, 230400, 460800
    
    // Neural Network Architecture
    parameter INPUT_SIZE = 784,             // 28x28 MNIST images
    parameter HIDDEN_SIZE = 32,             // Hidden layer neurons
    parameter OUTPUT_SIZE = 10,             // Output classes (digits 0-9)
    
    // *** CONFIGURE BIT WIDTHS HERE ***
    // Adjust these parameters based on your precision requirements and FPGA resources
    parameter INPUT_WIDTH = 8,              // Input pixel bit width (8-bit for 0-255 grayscale)
    parameter ACTIVATION_WIDTH = 32,        // Internal activation bit width
    parameter WEIGHT_WIDTH = 8,             // Weight bit width  
    parameter BIAS_WIDTH = 8,              // Bias bit width
    parameter MAC_A_WIDTH = 32,              // MAC unit input A width
    parameter MAC_B_WIDTH = 8,              // MAC unit input B width  
    parameter MAC_UNITS = 8                 // Number of parallel MAC units (adjust for speed vs resources)
) (
    input clk,                              // 100MHz system clock
    input reset,                            // Reset button
    
    // UART physical interface (connect to Basys3 UART pins)
    input uart_rx,                          // UART receive line
    output uart_tx,                         // UART transmit line
    
    // Debug/Status outputs (optional - connect to LEDs)
    output reg [3:0] debug_state,           // Current state for debugging
    output reg model_busy,                  // Model is processing
    output reg signed [3:0] predicted_digit        // Last predicted digit (for LED display)
);

    // State machine for main control
    localparam STATE_IDLE = 0; // Waiting for data
    localparam STATE_RECEIVE_IMAGE = 1; // Receiving 784 bytes of image data
    localparam STATE_PROCESS = 2; // Running neural network inference
    localparam STATE_SEND_RESULT = 3; // Sending predicted digit back
    localparam STATE_ERROR = 4; // Error state
    
    reg [3:0] current_state;
    
    // Image buffer to store received pixels
    reg [INPUT_WIDTH-1:0] image_buffer [0:INPUT_SIZE-1];
    reg [15:0] pixel_count;  // Counter for received pixels (0 to 783)
    
    // UART interface signals
    wire [7:0] uart_rx_data;
    wire uart_rx_valid;
    reg uart_rx_ready;
    
    reg [7:0] uart_tx_data;
    reg uart_tx_valid;
    wire uart_tx_ready;
    
    // Model interface signals  
    reg model_enable, model_reset_reg;
    wire signed [ACTIVATION_WIDTH-1:0] model_output [0:OUTPUT_SIZE-1];
    wire model_reset, model_done;

    assign model_reset = reset || model_reset_reg;
    
    // Result processing
    reg [7:0] output_index_temp;
    reg [7:0] max_output_index;
    reg signed [ACTIVATION_WIDTH-1:0] max_output_value;
    
    // Interface signals to handle array connections
    // Since Vivado cannot directly connect memory arrays to ports,
    // we need to create individual wires for each array element
    wire [INPUT_WIDTH-1:0] model_input_layer [0:INPUT_SIZE-1];
    wire signed [ACTIVATION_WIDTH-1:0] model_output_layer [0:OUTPUT_SIZE-1];
    
    // Connect image_buffer to model input through generate block
    genvar i;
    generate
        for (i = 0; i < INPUT_SIZE; i = i + 1) begin : gen_input_connections
            assign model_input_layer[i] = image_buffer[i];
        end
    endgenerate
    
    // Connect model output to local model_output array through generate block
    generate
        for (i = 0; i < OUTPUT_SIZE; i = i + 1) begin : gen_output_connections
            assign model_output[i] = model_output_layer[i];
        end
    endgenerate
    
    // Instantiate UART module
    uart #(
        .CLOCK_FREQ(CLOCK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) uart_inst (
        .clk(clk),
        .reset(reset),
        .rx(uart_rx),
        .tx(uart_tx),
        .rx_data(uart_rx_data),
        .rx_valid(uart_rx_valid),
        .rx_ready(uart_rx_ready),
        .tx_data(uart_tx_data),
        .tx_valid(uart_tx_valid),
        .tx_ready(uart_tx_ready)
    );
    
    // Instantiate neural network model
    model #(
        .INPUT_SIZE(INPUT_SIZE),
        .HIDDEN_SIZE(HIDDEN_SIZE),
        .OUTPUT_SIZE(OUTPUT_SIZE),
        .INPUT_WIDTH(INPUT_WIDTH),
        .ACTIVATION_WIDTH(ACTIVATION_WIDTH),
        .MAC_UNITS(MAC_UNITS),
        .MAC_A_WIDTH(MAC_A_WIDTH),
        .MAC_B_WIDTH(MAC_B_WIDTH),
        .WEIGHT_WIDTH(WEIGHT_WIDTH),
        .BIAS_WIDTH(BIAS_WIDTH)
    ) model_inst (
        .clk(clk),
        .reset(model_reset),
        .enable(model_enable),
        .input_layer(model_input_layer),
        .output_layer(model_output_layer),
        .done(model_done)
    );
    
    // Main state machine
    always @(posedge clk) begin
        if (reset == 'b1) begin
            current_state <= STATE_IDLE;
            pixel_count <= 0;
            model_enable <= 0;
            uart_rx_ready <= 1;
            uart_tx_valid <= 0;
            uart_tx_data <= 0;
            debug_state <= 0;
            model_busy <= 0;
            predicted_digit <= 0;
            output_index_temp <= 0;
            max_output_index <= 0;
            max_output_value <= 0;
            
            // Clear image buffer
            for (integer i = 0; i < INPUT_SIZE; i = i + 1) begin
                image_buffer[i] <= 0;
            end
            
        end else begin
            debug_state <= current_state;
            
            case (current_state)
                STATE_IDLE: begin
                    model_busy <= 0;
                    uart_rx_ready <= 1;
                    model_enable <= 0;
                    model_reset_reg <= 0;
                    pixel_count <= 0;
                    
                    // Wait for first byte of image data
                    if (uart_rx_valid == 'b1 && uart_rx_ready == 'b1) begin
                        image_buffer[0] <= uart_rx_data;
                        pixel_count <= 1;
                        current_state <= STATE_RECEIVE_IMAGE;
                    end
                end
                
                STATE_RECEIVE_IMAGE: begin
                    model_busy <= 1;
                    uart_rx_ready <= 1;
                    
                    // Receive remaining pixels
                    if (uart_rx_valid == 'b1 && uart_rx_ready == 'b1) begin
                        image_buffer[pixel_count] <= uart_rx_data;
                        
                        // Check if we've received all pixels
                        if (pixel_count + 1 == INPUT_SIZE) begin
                            current_state <= STATE_PROCESS;
                            uart_rx_ready <= 0;  // Stop receiving
                        end else begin
                            pixel_count <= pixel_count + 1;
                        end
                    end
                end
                
                STATE_PROCESS: begin
                    model_busy <= 1;
                    uart_rx_ready <= 0;
                    
                    if (model_enable == 'b0 && model_done == 'b0) begin
                        // Start model inference
                        model_enable <= 1;
                        output_index_temp <= 0;
                    end else if (model_done == 'b1) begin
                        // Model finished, find maximum output
                        model_enable <= 0;
                        
                        // Find the index with maximum activation (predicted digit)
                        if (output_index_temp == 0) begin
                            output_index_temp <= 1;
                            max_output_value <= model_output[0];
                            max_output_index <= 0;
                        end else if (output_index_temp == OUTPUT_SIZE) begin
                            predicted_digit <= max_output_index[3:0];
                            current_state <= STATE_SEND_RESULT;
                            model_reset_reg <= 1;
                        end else begin
                            if (model_output[output_index_temp] > max_output_value) begin
                                max_output_index <= output_index_temp;
                                max_output_value <= model_output[output_index_temp];
                            end
                            output_index_temp <= output_index_temp + 1;
                        end
                    end
                end
                
                STATE_SEND_RESULT: begin
                    model_busy <= 0;

                    if (uart_tx_valid == 'b0) begin
                        // Send predicted digit as ASCII character ('0' to '9')
                        uart_tx_data <= 8'h30 + max_output_index;  // Convert to ASCII
                        uart_tx_valid <= 1;
                    end else if (uart_tx_ready == 'b1 && uart_tx_valid == 'b1) begin
                        // Transmission started, clear valid signal
                        uart_tx_valid <= 0;
                        current_state <= STATE_IDLE;  // Ready for next image
                        
                    end
                end
                
                STATE_ERROR: begin
                    // Error recovery - return to idle after reset
                    model_busy <= 0;
                    uart_rx_ready <= 0;
                    model_enable <= 0;
                    model_reset_reg <= 0;
                    // Stay in error state until reset
                end
                
                default: begin
                    current_state <= STATE_ERROR;
                end
            endcase
        end
    end

endmodule
