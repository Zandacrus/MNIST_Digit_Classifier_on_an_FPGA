module model #(
    parameter INPUT_SIZE, 
    parameter HIDDEN_SIZE, 
    parameter OUTPUT_SIZE, 
    parameter INPUT_WIDTH, 
    parameter ACTIVATION_WIDTH, 
    parameter MAC_UNITS, 
    parameter MAC_A_WIDTH, 
    parameter MAC_B_WIDTH,
    parameter MAC_C_WIDTH,
    parameter MAC_OUT_WIDTH
) (
    input clk,
    input reset,
    input enable,
    input unsigned [INPUT_WIDTH-1:0] input_layer [0:INPUT_SIZE-1],
    output reg [ACTIVATION_WIDTH-1:0] output_layer [0:OUTPUT_SIZE-1],
    output reg done
);
    // Compile-time constants
    localparam HIDDEN_LAYER_BASE_INDEX = ((HIDDEN_SIZE-1)/MAC_UNITS) * MAC_UNITS;
    localparam OUTPUT_LAYER_BASE_INDEX = ((OUTPUT_SIZE-1)/MAC_UNITS) * MAC_UNITS;

    // Load the weights and biases from the fpga_weights folder using readmemh
    // Use 1D arrays for direct readmemh compatibility
    reg signed [7:0] w1 [0:HIDDEN_SIZE*INPUT_SIZE-1];   // 32*784 = 25,088 elements
    reg signed [7:0] b1 [0:HIDDEN_SIZE-1];              // 32 elements
    reg signed [7:0] w2 [0:OUTPUT_SIZE*HIDDEN_SIZE-1];  // 10*32 = 320 elements
    reg signed [7:0] b2 [0:OUTPUT_SIZE-1];              // 10 elements

    reg signed [ACTIVATION_WIDTH-1:0] hidden_layer [0:HIDDEN_SIZE-1]; // 32 elements

    reg mac_enable [0:MAC_UNITS-1];
    reg unsigned [MAC_A_WIDTH-1:0] mac_a [0:MAC_UNITS-1];
    reg signed [MAC_B_WIDTH-1:0] mac_b [0:MAC_UNITS-1];
    reg signed [MAC_C_WIDTH-1:0] mac_c [0:MAC_UNITS-1];
    reg signed [MAC_OUT_WIDTH-1:0] mac_output [0:MAC_UNITS-1];

    mac #(
        .A_WIDTH(MAC_A_WIDTH),
        .B_WIDTH(MAC_B_WIDTH),
        .C_WIDTH(MAC_C_WIDTH),
        .OUT_WIDTH(MAC_OUT_WIDTH)
    ) mac_units [0:MAC_UNITS-1] (
        .clk(clk),
        .reset(reset),
        .enable(mac_enable),
        .a(mac_a),
        .b(mac_b),
        .c(mac_c),
        .out(mac_output)
    );

    reg current_layer; // 0: hidden_layer, 1: output_layer
    reg unsigned [16:0] prev_layer_index, next_layer_index;
    reg done_internal;

    initial begin
        // Load the weights and biases from the fpga_weights folder using readmemh
        $readmemh("fpga_weights/w1.mem", w1);
        $readmemh("fpga_weights/b1.mem", b1);
        $readmemh("fpga_weights/w2.mem", w2);
        $readmemh("fpga_weights/b2.mem", b2);

        for (int i = 0; i < HIDDEN_SIZE; i++) begin
            hidden_layer[i] <= 0;
        end
        for (int i = 0; i < OUTPUT_SIZE; i++) begin
            output_layer[i] <= 0;
        end
        current_layer <= 0; // hidden_layer
        prev_layer_index <= 0;
        next_layer_index <= 0;
        done_internal <= 0;
        done <= 0;
    end
    
    always @(negedge clk) begin
        if (enable && !done_internal) begin
            // load data
            for (int i = 0; i < MAC_UNITS; i++) begin
                // load inputs to mac units
                if (next_layer_index + i < ((current_layer == 0) ? HIDDEN_SIZE : OUTPUT_SIZE)) begin
                    mac_enable[i] <= 1;
                    mac_a[i] <= (current_layer == 0) ? input_layer[prev_layer_index] : hidden_layer[prev_layer_index];
                    mac_b[i] <= (current_layer == 0) ? w1[(next_layer_index + i) * INPUT_SIZE + prev_layer_index] : w2[(next_layer_index + i) * HIDDEN_SIZE + prev_layer_index];
                    if (prev_layer_index == 0) begin
                        // load next neuron biases to mac_c
                        mac_c[i] <= (current_layer == 0) ? b1[next_layer_index + i] : b2[next_layer_index + i];
                    end else begin
                        mac_c[i] <= mac_output[i];
                    end
                end else begin
                    mac_enable[i] <= 0;
                end

                if (prev_layer_index == 0) begin
                    // assign mac_output to corresponding neuron
                    if (current_layer == 0) begin
                        if (next_layer_index > 0) begin
                            hidden_layer[next_layer_index - MAC_UNITS + i] <= mac_output[i];
                        end
                    end else if (next_layer_index == 0) begin
                        if (HIDDEN_LAYER_BASE_INDEX + i < HIDDEN_SIZE) begin
                            hidden_layer[HIDDEN_LAYER_BASE_INDEX + i] <= mac_output[i];
                        end
                    end else begin
                        output_layer[next_layer_index - MAC_UNITS + i] <= mac_output[i];
                    end
                end
            end
            
            if (prev_layer_index + 1 == ((current_layer == 0) ? INPUT_SIZE : HIDDEN_SIZE)) begin
                prev_layer_index <= 0;
                if (next_layer_index + MAC_UNITS >= ((current_layer == 0) ? HIDDEN_SIZE : OUTPUT_SIZE)) begin
                    if (current_layer == 0) begin
                        current_layer <= 1;
                    end else begin
                        current_layer <= 0;
                        done_internal <= 1;
                    end
                    next_layer_index <= 0;
                end else begin
                    next_layer_index <= next_layer_index + MAC_UNITS;
                end
            end else begin
                prev_layer_index <= prev_layer_index + 1;
            end
        end else if (done_internal) begin
            // assign mac_output to corresponding output_layer element
            for (int i = 0; OUTPUT_LAYER_BASE_INDEX + i < OUTPUT_SIZE; i++) begin
                output_layer[OUTPUT_LAYER_BASE_INDEX + i] <= mac_output[i];
            end
            // disable all mac_units
            for (int i = 0; i < MAC_UNITS; i++) begin
                mac_enable[i] <= 0;
            end
            done <= 1;
        end
    end

endmodule