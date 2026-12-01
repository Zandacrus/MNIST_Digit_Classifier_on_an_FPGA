## Basys3 Board Constraints for MNIST Digit Classifier
## This file defines pin assignments for the Basys3 FPGA board

## Clock Signal (100MHz)
set_property PACKAGE_PIN W5 [get_ports clk]
set_property IOSTANDARD LVCMOS33 [get_ports clk]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports clk]

## Reset Button (Center button)
set_property PACKAGE_PIN U18 [get_ports reset]
set_property IOSTANDARD LVCMOS33 [get_ports reset]

## UART Interface
set_property PACKAGE_PIN B18 [get_ports uart_rx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rx]
set_property PACKAGE_PIN A18 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]

## Debug LEDs (Optional - for status indication)
## LED0-3: Current state indication
set_property PACKAGE_PIN U16 [get_ports {debug_state[0]}]
set_property PACKAGE_PIN E19 [get_ports {debug_state[1]}]
set_property PACKAGE_PIN U19 [get_ports {debug_state[2]}]
set_property PACKAGE_PIN V19 [get_ports {debug_state[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {debug_state[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {debug_state[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {debug_state[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {debug_state[3]}]

## LED4: Model busy indicator
set_property PACKAGE_PIN W18 [get_ports model_busy]
set_property IOSTANDARD LVCMOS33 [get_ports model_busy]

## LED5-8: Predicted digit display (binary representation)
set_property PACKAGE_PIN U15 [get_ports {predicted_digit[0]}]
set_property PACKAGE_PIN U14 [get_ports {predicted_digit[1]}]
set_property PACKAGE_PIN V14 [get_ports {predicted_digit[2]}]
set_property PACKAGE_PIN V13 [get_ports {predicted_digit[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {predicted_digit[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {predicted_digit[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {predicted_digit[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {predicted_digit[3]}]

## Timing Constraints
## Allow some timing flexibility for the neural network computation
set_max_delay -from [get_clocks sys_clk_pin] -to [all_outputs] 20.0
set_min_delay -from [get_clocks sys_clk_pin] -to [all_outputs] 0.0

## Configuration
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
