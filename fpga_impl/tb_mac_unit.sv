`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Simple MAC Unit Testbench
// Tests the multiply-accumulate unit in isolation
////////////////////////////////////////////////////////////////////////////////

module tb_mac_unit();

    localparam MAC_UNITS = 4;
    localparam A_WIDTH = 8;
    localparam B_WIDTH = 8;
    localparam C_WIDTH = 17;
    localparam OUT_WIDTH = 17;
    localparam MATRIX_SIZE = 4;

    reg clk = 0, reset = 1;
    reg [7:0] A[0:MATRIX_SIZE-1][0:MATRIX_SIZE-1], V[0:MATRIX_SIZE-1], R[0:MATRIX_SIZE-1]; // A*V = R
    
    always #5 clk = ~clk;
    
    reg [A_WIDTH-1:0] a[0:MAC_UNITS-1];
    reg [B_WIDTH-1:0] b[0:MAC_UNITS-1];
    reg [C_WIDTH-1:0] c[0:MAC_UNITS-1];
    wire [OUT_WIDTH-1:0] out[0:MAC_UNITS-1];
    reg enable[0:MAC_UNITS-1];

    reg [7:0] col_progress = 0;
    reg [7:0] row_progress = 0;
    
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : mac_gen
            mac #(.A_WIDTH(8), .B_WIDTH(8), .C_WIDTH(17), .OUT_WIDTH(17)) mac_inst (
                .clk(clk), .reset(reset), .enable(enable[i]),
                .a(a[i]), .b(b[i]), .c(c[i]), .out(out[i])
            );
        end
    endgenerate

    always @(negedge clk) begin
        if (reset) begin
            for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
                enable[i] <= 0;
            end
        end
        else if (col_progress < MATRIX_SIZE) begin
            for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
                a[i] <= A[row_progress+i][col_progress];
                b[i] <= V[col_progress];
                c[i] <= (col_progress == 0) ? 0 : out[i];
                enable[i] <= 1;
            end
            col_progress <= col_progress + 1;
        end else if (row_progress < MATRIX_SIZE) begin

            for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
                R[row_progress+i] <= out[i];
                $display("R[%0d] = %0d", row_progress+i, out[i]);
            end
            
            for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
                a[i] <= A[row_progress+MAC_UNITS+i][col_progress];
                b[i] <= V[col_progress];
                c[i] <= (col_progress == 0) ? 0 : out[i];
                enable[i] <= 1;
            end
            col_progress <= 1;
            row_progress <= row_progress + MAC_UNITS;
        end
        else begin
            for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
                enable[i] <= 0;
            end

            // display the result
            $display("Result:");
            for (integer i = 0; i < MATRIX_SIZE; i = i + 1) begin
                $display("%0d ", R[i]);
            end
            $display("");
            $finish;
        end
    end
    
    initial begin

        for (integer i = 0; i < MATRIX_SIZE; i = i + 1) begin
            for (integer j = 0; j < MATRIX_SIZE; j = j + 1) begin
                A[i][j] <= i * MATRIX_SIZE + j + 1;
            end
        end

        for (integer i = 0; i < MATRIX_SIZE; i = i + 1) begin
            V[i] <= i + 1;
        end

        col_progress <= 0;
        row_progress <= 0;

        for (integer i = 0; i < MAC_UNITS; i = i + 1) begin
            enable[i] <= 0;
        end

        reset <= 1;

        #1;
        // display the matrix and vector
        $display("Matrix:");
        for (integer i = 0; i < MATRIX_SIZE; i = i + 1) begin
            for (integer j = 0; j < MATRIX_SIZE; j = j + 1) begin
                $write("%0d ", A[i][j]);
            end
            $display("");
        end
        $display("\nVector:");
        for (integer i = 0; i < MATRIX_SIZE; i = i + 1) begin
            $write("%0d ", V[i]);
        end
        $display("");

        #10 reset = 0;
    end
endmodule