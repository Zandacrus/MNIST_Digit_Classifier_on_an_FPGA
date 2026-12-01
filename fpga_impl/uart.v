module uart #(
    parameter CLOCK_FREQ = 100_000_000,  // 100MHz system clock
    parameter BAUD_RATE = 115200          // Configurable baud rate (common: 9600, 115200, 230400)
) (
    input clk,
    input reset,
    
    // UART physical interface
    input rx,           // UART receive line
    output tx,          // UART transmit line
    
    // Receive interface
    output reg [7:0] rx_data,
    output reg rx_valid,
    input rx_ready,
    
    // Transmit interface
    input [7:0] tx_data,
    input tx_valid,
    output reg tx_ready
);

    // Calculate baud rate divisor
    localparam BAUD_DIVISOR = CLOCK_FREQ / BAUD_RATE;
    localparam BAUD_COUNTER_WIDTH = $clog2(BAUD_DIVISOR);
    
    // Receiver state machine
    localparam RX_IDLE = 0;
    localparam RX_START = 1;
    localparam RX_DATA = 2;
    localparam RX_STOP = 3;
    
    // Transmitter state machine  
    localparam TX_IDLE = 0;
    localparam TX_START = 1;
    localparam TX_DATA = 2;
    localparam TX_STOP = 3;
    
    // Receiver signals
    reg[2:0] rx_state;
    reg [BAUD_COUNTER_WIDTH-1:0] rx_baud_counter;
    reg [2:0] rx_bit_counter;
    reg [7:0] rx_shift_reg;
    
    // Transmitter signals
    reg[2:0] tx_state;
    reg [BAUD_COUNTER_WIDTH-1:0] tx_baud_counter;
    reg [2:0] tx_bit_counter;
    reg [7:0] tx_shift_reg;
    reg tx_reg;
    
    assign tx = tx_reg;
    
    // UART Receiver
    always @(posedge clk) begin
        if (reset == 'b1) begin
            rx_state <= RX_IDLE;
            rx_baud_counter <= 0;
            rx_bit_counter <= 0;
            rx_data <= 0;
            rx_valid <= 0;
            rx_shift_reg <= 0;
        end else begin
            rx_valid <= 0;  // Default: no new data
            
            case (rx_state)
                RX_IDLE: begin
                    if (rx == 'b0) begin  // Start bit detected (falling edge)
                        rx_state <= RX_START;
                        rx_baud_counter <= BAUD_DIVISOR / 2;  // Sample in middle of bit
                    end
                end
                
                RX_START: begin
                    if (rx_baud_counter == 0) begin
                        if (rx == 'b0) begin  // Confirm start bit
                            rx_state <= RX_DATA;
                            rx_baud_counter <= BAUD_DIVISOR - 1;
                            rx_bit_counter <= 0;
                        end else begin
                            rx_state <= RX_IDLE;  // False start
                        end
                    end else begin
                        rx_baud_counter <= rx_baud_counter - 1;
                    end
                end
                
                RX_DATA: begin
                    if (rx_baud_counter == 0) begin
                        rx_shift_reg <= {rx, rx_shift_reg[7:1]};  // LSB first
                        rx_bit_counter <= rx_bit_counter + 1;
                        rx_baud_counter <= BAUD_DIVISOR - 1;
                        
                        if (rx_bit_counter == 7) begin
                            rx_state <= RX_STOP;
                        end
                    end else begin
                        rx_baud_counter <= rx_baud_counter - 1;
                    end
                end
                
                RX_STOP: begin
                    if (rx_baud_counter == 0) begin
                        if (rx == 'b1) begin  // Valid stop bit
                            rx_data <= rx_shift_reg;
                            rx_valid <= 1;
                        end
                        rx_state <= RX_IDLE;
                    end else begin
                        rx_baud_counter <= rx_baud_counter - 1;
                    end
                end
                
                default: rx_state <= RX_IDLE;
            endcase
        end
    end
    
    // UART Transmitter
    always @(posedge clk) begin
        if (reset == 'b1) begin
            tx_state <= TX_IDLE;
            tx_baud_counter <= 0;
            tx_bit_counter <= 0;
            tx_shift_reg <= 0;
            tx_reg <= 1;  // Idle high
            tx_ready <= 1;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    tx_reg <= 1;  // Idle high
                    tx_ready <= 1;
                    
                    if (tx_valid == 'b1 && tx_ready == 'b1) begin
                        tx_shift_reg <= tx_data;
                        tx_state <= TX_START;
                        tx_baud_counter <= BAUD_DIVISOR - 1;
                        tx_ready <= 0;
                    end
                end
                
                TX_START: begin
                    tx_reg <= 0;  // Start bit (low)
                    
                    if (tx_baud_counter == 0) begin
                        tx_state <= TX_DATA;
                        tx_baud_counter <= BAUD_DIVISOR - 1;
                        tx_bit_counter <= 0;
                    end else begin
                        tx_baud_counter <= tx_baud_counter - 1;
                    end
                end
                
                TX_DATA: begin
                    tx_reg <= tx_shift_reg[0];  // LSB first
                    
                    if (tx_baud_counter == 0) begin
                        tx_shift_reg <= {1'b0, tx_shift_reg[7:1]};
                        tx_bit_counter <= tx_bit_counter + 1;
                        tx_baud_counter <= BAUD_DIVISOR - 1;
                        
                        if (tx_bit_counter == 7) begin
                            tx_state <= TX_STOP;
                        end
                    end else begin
                        tx_baud_counter <= tx_baud_counter - 1;
                    end
                end
                
                TX_STOP: begin
                    tx_reg <= 1;  // Stop bit (high)
                    
                    if (tx_baud_counter == 0) begin
                        tx_state <= TX_IDLE;
                        tx_ready <= 1;
                    end else begin
                        tx_baud_counter <= tx_baud_counter - 1;
                    end
                end
                
                default: tx_state <= TX_IDLE;
            endcase
        end
    end

endmodule