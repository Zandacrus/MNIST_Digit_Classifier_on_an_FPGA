module mac #(
    parameter A_WIDTH = 32,
    parameter B_WIDTH = 8,
    parameter C_WIDTH = 32,
    parameter OUT_WIDTH = 32
) (
    input clk,
    input reset,
    input enable,
    input signed [A_WIDTH-1:0] a,
    input signed [B_WIDTH-1:0] b,
    input signed [C_WIDTH-1:0] c,
    (* use_dsp = "yes", pipeline_stages = 2 *) output reg signed [OUT_WIDTH-1:0] out
);
    // Compile-time constants
    localparam MIN_OUT_WIDTH = (A_WIDTH >= 2*B_WIDTH) ? A_WIDTH : A_WIDTH + B_WIDTH + 1; // +1 for addition with C
    
    // Compile-time parameter validation
    generate
        if (OUT_WIDTH < MIN_OUT_WIDTH) begin : gen_out_width_check
            initial begin
                $error("OUT_WIDTH (%0d) must be >= %0d (A_WIDTH + B_WIDTH + 1 = %0d + %0d + 1) to avoid overflow", 
                       OUT_WIDTH, MIN_OUT_WIDTH, A_WIDTH, B_WIDTH);
            end
        end
        
        if (C_WIDTH > OUT_WIDTH) begin : gen_c_width_check
            initial begin
                $error("C_WIDTH (%0d) must be <= OUT_WIDTH (%0d)", C_WIDTH, OUT_WIDTH);
            end
        end
    endgenerate

    // 2-stage pipeline for optimal DSP performance  
    reg signed [A_WIDTH-1:0] a_reg;
    reg signed [B_WIDTH-1:0] b_reg;
    reg signed [C_WIDTH-1:0] c_reg;
    reg enable_reg;

    initial begin
        out <= 0;
        a_reg <= 0;
        b_reg <= 0;
        c_reg <= 0;
        enable_reg <= 0;
    end

    always @(posedge clk) begin
        if (reset) begin
            out <= 0;
            a_reg <= 0;
            b_reg <= 0;
            c_reg <= 0;
            enable_reg <= 0;
        end else begin
            // Stage 1: Input registers
            if (enable) begin
                a_reg <= a;
                b_reg <= b;
                c_reg <= c;
            end
            enable_reg <= enable;
            
            // Stage 2: MAC operation (multiply and add in single DSP)
            if (enable_reg) begin
                out <= a_reg * b_reg + c_reg;
            end
        end
    end

endmodule