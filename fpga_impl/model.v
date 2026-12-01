module model #(
    parameter INPUT_SIZE = 784,
    parameter HIDDEN_SIZE = 32,
    parameter OUTPUT_SIZE = 10,
    parameter INPUT_WIDTH = 8,
    parameter ACTIVATION_WIDTH = 32,
    parameter MAC_A_WIDTH = 32,
    parameter MAC_B_WIDTH = 8,
    parameter WEIGHT_WIDTH = 8,
    parameter BIAS_WIDTH = 8,
    parameter MAC_UNITS = 8
) (
    input clk,
    input reset,
    input enable,
    input unsigned [INPUT_WIDTH-1:0] input_layer [0:INPUT_SIZE-1],
    output reg signed [ACTIVATION_WIDTH-1:0] output_layer [0:OUTPUT_SIZE-1],
    output reg done
);
    // Compile-time constants
    localparam HIDDEN_LAYER_BASE_INDEX = ((HIDDEN_SIZE-1)/MAC_UNITS) * MAC_UNITS;
    localparam OUTPUT_LAYER_BASE_INDEX = ((OUTPUT_SIZE-1)/MAC_UNITS) * MAC_UNITS;
    localparam MAC_OUT_WIDTH = ACTIVATION_WIDTH;
    localparam MAC_C_WIDTH = ACTIVATION_WIDTH;

    // Use Block RAM attributes for weight storage
    (* ram_style = "block" *) reg signed [WEIGHT_WIDTH-1:0] w1 [0:HIDDEN_SIZE*INPUT_SIZE-1];   // Ex, 32*784 = 25,088 elements
    (* ram_style = "block" *) reg signed [BIAS_WIDTH-1:0] b1 [0:HIDDEN_SIZE-1];              // Ex, 32 elements
    (* ram_style = "block" *) reg signed [WEIGHT_WIDTH-1:0] w2 [0:OUTPUT_SIZE*HIDDEN_SIZE-1];  // Ex, 10*32 = 320 elements
    (* ram_style = "block" *) reg signed [BIAS_WIDTH-1:0] b2 [0:OUTPUT_SIZE-1];              // Ex, 10 elements

    reg unsigned [16:0] w1_addr [0:MAC_UNITS-1];
    reg unsigned [16:0] w2_addr [0:MAC_UNITS-1];
    reg unsigned [16:0] b1_addr [0:MAC_UNITS-1];
    reg unsigned [16:0] b2_addr [0:MAC_UNITS-1];

    reg signed [WEIGHT_WIDTH-1:0] w1_reg [0:MAC_UNITS-1];
    reg signed [BIAS_WIDTH-1:0] b1_reg [0:MAC_UNITS-1];
    reg signed [WEIGHT_WIDTH-1:0] w2_reg [0:MAC_UNITS-1];
    reg signed [BIAS_WIDTH-1:0] b2_reg [0:MAC_UNITS-1];

    reg signed [ACTIVATION_WIDTH-1:0] hidden_layer [0:HIDDEN_SIZE-1]; // Ex, 32 elements

    reg mac_enable [0:MAC_UNITS-1];
    reg signed [MAC_A_WIDTH-1:0] mac_a [0:MAC_UNITS-1];
    reg signed [MAC_B_WIDTH-1:0] mac_b [0:MAC_UNITS-1];
    reg signed [MAC_C_WIDTH-1:0] mac_c [0:MAC_UNITS-1];
    reg signed [MAC_OUT_WIDTH-1:0] mac_output [0:MAC_UNITS-1];

    // State variables
    reg current_layer; // 0: hidden_layer, 1: output_layer
    reg unsigned [16:0] prev_layer_index, next_layer_index;
    reg done_internal;
    reg enable_reg1, enable_reg2, enable_reg3;

    // Compile-time parameter validation
    generate
        if (MAC_A_WIDTH < INPUT_WIDTH) begin : gen_mac_a_width_check_1
            initial begin
                $error("MAC_A_WIDTH (%0d) must be >= INPUT_WIDTH (%0d)", MAC_A_WIDTH, INPUT_WIDTH);
            end
        end

        if (MAC_A_WIDTH < ACTIVATION_WIDTH) begin : gen_mac_a_width_check_2
            initial begin
                $error("MAC_A_WIDTH (%0d) must be >= ACTIVATION_WIDTH (%0d)", MAC_A_WIDTH, ACTIVATION_WIDTH);
            end
        end
        
        if (MAC_B_WIDTH < WEIGHT_WIDTH) begin : gen_mac_b_width_check
            initial begin
                $error("MAC_B_WIDTH (%0d) must be >= WEIGHT_WIDTH (%0d)", MAC_B_WIDTH, WEIGHT_WIDTH);
            end
        end
        
        if (MAC_C_WIDTH < BIAS_WIDTH) begin : gen_mac_c_width_check
            initial begin
                $error("MAC_C_WIDTH (%0d) must be >= BIAS_WIDTH (%0d)", MAC_C_WIDTH, BIAS_WIDTH);
            end
        end
    endgenerate

    // Generate MAC units individually with proper port connections
    genvar mac_idx;
    generate
        for (mac_idx = 0; mac_idx < MAC_UNITS; mac_idx = mac_idx + 1) begin : gen_mac_units
            mac #(
                .A_WIDTH(MAC_A_WIDTH),
                .B_WIDTH(MAC_B_WIDTH),
                .C_WIDTH(MAC_C_WIDTH),
                .OUT_WIDTH(MAC_OUT_WIDTH)
            ) mac_unit (
                .clk(clk),
                .reset(reset),
                .enable(mac_enable[mac_idx]),
                .a(mac_a[mac_idx]),
                .b(mac_b[mac_idx]),
                .c(mac_c[mac_idx]),
                .out(mac_output[mac_idx])
            );
        end
    endgenerate
    
    initial begin
        // Load the weights and biases from the fpga_weights folder using readmemh
        $readmemh("w1.mif", w1);
        $readmemh("b1.mif", b1);
        $readmemh("w2.mif", w2);
        $readmemh("b2.mif", b2);

        // print the weights and biases
        $display("w1:");
        for (integer i = 0; i < HIDDEN_SIZE*INPUT_SIZE; i = i + 1) begin
            $write("%d ", w1[i]);
        end
        $display("");
        $display("b1:");
        for (integer i = 0; i < HIDDEN_SIZE; i = i + 1) begin
            $write("%d ", b1[i]);
        end
        $display("");
        $display("w2:");
        for (integer i = 0; i < OUTPUT_SIZE*HIDDEN_SIZE; i = i + 1) begin
            $write("%d ", w2[i]);
        end
        $display("");
        $display("b2:");
        for (integer i = 0; i < OUTPUT_SIZE; i = i + 1) begin
            $write("%d ", b2[i]);
        end
        $display("");
        
        for (integer i = 0; i < HIDDEN_SIZE; i = i + 1) begin
            hidden_layer[i] <= 0;
        end
        for (integer i = 0; i < OUTPUT_SIZE; i = i + 1) begin
            output_layer[i] <= 0;
        end
        current_layer <= 'b0; // hidden_layer
        prev_layer_index <= 0;
        next_layer_index <= 0;
        done_internal <= 'b0;
        done <= 'b0;
        enable_reg1 <= 'b0;
        enable_reg2 <= 'b1;
        enable_reg3 <= 'b1;
    end
    
    always @(posedge clk) begin
        if (reset == 'b1) begin
            for (integer i = 0; i < HIDDEN_SIZE; i = i + 1) begin
                hidden_layer[i] <= 0;
            end
            for (integer i = 0; i < OUTPUT_SIZE; i = i + 1) begin
                output_layer[i] <= 0;
            end
            
            current_layer <= 'b0;
            prev_layer_index <= 0;
            next_layer_index <= 0;
            done_internal <= 'b0;
            done <= 'b0;
            enable_reg1 <= 'b0;
            enable_reg2 <= 'b1;
            enable_reg3 <= 'b1;
            
            for (int unsigned i = 0; i < MAC_UNITS; i = i + 1) begin
                w1_addr[i] <= i * INPUT_SIZE;
                w2_addr[i] <= i * HIDDEN_SIZE;
                b1_addr[i] <= i;
                b2_addr[i] <= i;
            end
        end else begin
            if (enable_reg1 == 'b1 && done_internal == 'b0) begin // load input
                for  (int unsigned i = 0; i < MAC_UNITS; i = i + 1) begin
                    // load inputs to mac units
                    if (next_layer_index + i < ((current_layer == 0) ? HIDDEN_SIZE : OUTPUT_SIZE)) begin
                        mac_enable[i] <= 'b1;

                        mac_a[i] <= (current_layer == 0) ? 
                            input_layer[prev_layer_index] : hidden_layer[prev_layer_index];
                        
                        // if (current_layer == 0 && next_layer_index == 0 && i == 0) 
                        //     $display("mac_a[%d] <= %d (%b)", i, mac_a[i], mac_a[i]);
                        
                        mac_b[i] <= (current_layer == 0) ? w1_reg[i] : w2_reg[i];
                        
                        // if (current_layer == 0 && next_layer_index == 0 && i == 0) 
                        //     $display("mac_b[%d] <= %d (%b)", i, mac_b[i], mac_b[i]);
                        
                        if (prev_layer_index == 0) begin
                            // load next neuron biases to mac_c
                            mac_c[i] <= (current_layer == 0) ? b1_reg[i] : b2_reg[i];
                            
                            // if (current_layer == 0 && next_layer_index == 0 && i == 0) 
                            //     $display(".mac_c[%d] <= %d (%b)", i, mac_c[i], mac_c[i]);
                        end else begin
                            mac_c[i] <= mac_output[i];
                            
                            // if (current_layer == 0 && next_layer_index == 0 && i == 0) 
                            //     $display("mac_c[%d] <= %d (%b)", i, mac_c[i], mac_c[i]);
                        end
                    end else begin
                        mac_enable[i] <= 'b0;
                    end

                    if (prev_layer_index == 0) begin
                        // assign mac_output to corresponding neuron
                        if (current_layer == 0) begin
                            if (next_layer_index > 0) begin
                                hidden_layer[next_layer_index - MAC_UNITS + i] <= (mac_output[i]>0?mac_output[i]:0);
                                // if (next_layer_index == 0 && i == 0) 
                                //     $display("hidden_layer[%d] <= %d (%b)", next_layer_index - MAC_UNITS + i, (mac_output[i]>0?mac_output[i]:0), (mac_output[i]>0?mac_output[i]:0));
                            end
                        end else if (next_layer_index == 0) begin
                            if (HIDDEN_LAYER_BASE_INDEX + i < HIDDEN_SIZE) begin
                                hidden_layer[HIDDEN_LAYER_BASE_INDEX + i] <= (mac_output[i]>0?mac_output[i]:0);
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
                            current_layer <= 'b1;
                        end else begin
                            current_layer <= 'b0;
                            done_internal <= 'b1;
                        end
                        next_layer_index <= 0;
                    end else begin
                        next_layer_index <= next_layer_index + MAC_UNITS;
                    end
                end else begin
                    prev_layer_index <= prev_layer_index + 1;
                end

                enable_reg1 <= 'b0;
                enable_reg2 <= enable;
            end else if (enable_reg1 == 'b1 && done_internal == 'b1) begin
                // assign mac_output to corresponding output_layer element
                for (int unsigned i = 0; OUTPUT_LAYER_BASE_INDEX + i < OUTPUT_SIZE; i = i + 1) begin
                    output_layer[OUTPUT_LAYER_BASE_INDEX + i] <= mac_output[i];
                end
                // disable all mac_units
                for (int unsigned i = 0; i < MAC_UNITS; i = i + 1) begin
                    mac_enable[i] <= 'b0;
                end

                // print the hidden_layer
                $display("hidden_layer:");
                for (int unsigned i = 0; i < HIDDEN_SIZE; i = i + 1) begin
                    $write("%d ", hidden_layer[i]);
                end
                $display("");

                done <= 'b1;
                enable_reg1 <= 'b0;
                enable_reg2 <= enable;
            end

            if (enable_reg1 == 'b0 && enable_reg2 == 'b1 && enable_reg3 == 'b0) begin
                enable_reg3 <= 'b1;
                enable_reg2 <= 'b0;
                
                for (int unsigned i = 0; i < MAC_UNITS; i = i + 1) begin
                    w1_addr[i] <= (next_layer_index + i) * INPUT_SIZE + prev_layer_index;
                    w2_addr[i] <= (next_layer_index + i) * HIDDEN_SIZE + prev_layer_index;
                    b1_addr[i] <= next_layer_index + i;
                    b2_addr[i] <= next_layer_index + i;
                end
            end

            if (enable_reg1 == 'b0 && (enable == 'b1 || enable_reg2 == 'b0) && enable_reg3 == 'b1) begin
                enable_reg1 <= 'b1;
                enable_reg3 <= 'b0;

                for (int unsigned i = 0; i < MAC_UNITS; i = i + 1) begin
                    w1_reg[i] <= w1[w1_addr[i]];
                    w2_reg[i] <= w2[w2_addr[i]];
                    b1_reg[i] <= b1[b1_addr[i]];
                    b2_reg[i] <= b2[b2_addr[i]];
                end
            end

            if (enable_reg1 == 'b0 && enable_reg2 == 'b0 && enable_reg3 == 'b0) begin // reset
                enable_reg1 <= 'b0;
                enable_reg2 <= 'b1;
                enable_reg3 <= 'b1;
            end
        end
    end
endmodule