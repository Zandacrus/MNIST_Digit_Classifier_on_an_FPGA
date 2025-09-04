module mac #(
    parameter A_WIDTH,
    parameter B_WIDTH,
    parameter C_WIDTH,
    parameter OUT_WIDTH
) (
    input clk,
    input reset,
    input enable,
    input unsigned [A_WIDTH-1:0] a,
    input signed [B_WIDTH-1:0] b,
    input signed [C_WIDTH-1:0] c,
    (* use_dsp = "yes" *) output reg signed [OUT_WIDTH-1:0] out
);

    initial begin
        out <= 0;
    end

    always @(posedge clk) begin
        if (reset) begin
            out <= 0;
        end else if (enable) begin
            out <= a * b + c;
        end
    end

endmodule
