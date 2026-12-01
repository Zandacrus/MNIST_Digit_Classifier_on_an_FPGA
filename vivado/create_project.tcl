# Recreates the Vivado project for the Basys 3 (Artix-7 xc7a35tcpg236-1) from the
# sources in this repository. Originally built with Vivado 2025.1, default
# synthesis and implementation strategies.
#
# Run from the repository root:
#   vivado -mode batch -source vivado/create_project.tcl                  ;# create project only
#   vivado -mode batch -source vivado/create_project.tcl -tclargs --build ;# + synth, impl, bitstream
#
# The project is created in build/mnist_fpga/ (git-ignored). The bitstream ends up in
# build/mnist_fpga/mnist_fpga.runs/impl_1/driver.bit

set repo_dir  [file normalize [file join [file dirname [info script]] ..]]
set proj_name mnist_fpga
set proj_dir  [file join $repo_dir build $proj_name]
set jobs      8

create_project $proj_name $proj_dir -part xc7a35tcpg236-1 -force
# Board files are optional: the part number above is all the build needs.
if {[catch {set_property board_part digilentinc.com:basys3:part0:1.2 [current_project]}]} {
    puts "INFO: Basys 3 board files not installed; continuing with the bare part."
}
set_property target_language Verilog [current_project]

# --- Design sources -----------------------------------------------------------
# The RTL uses SystemVerilog constructs (unpacked-array ports, 'int unsigned' loop
# variables), so the .v files are compiled as SystemVerilog, as in the original project.
set rtl_files [glob [file join $repo_dir rtl *.v]]
add_files -norecurse -fileset sources_1 $rtl_files
set_property file_type SystemVerilog [get_files $rtl_files]

# Weight/bias memories are loaded with $readmemh("w1.mif") etc. by bare file name;
# adding them to the project lets synthesis and xsim find them.
add_files -norecurse -fileset sources_1 [glob [file join $repo_dir weights *.mif]]
# Test images are read by tb_mnist_classifier the same way.
add_files -norecurse -fileset sources_1 [glob [file join $repo_dir test_images *.mif]]

set_property top driver [get_filesets sources_1]

# --- Constraints --------------------------------------------------------------
add_files -norecurse -fileset constrs_1 [file join $repo_dir constraints basys3_constraints.xdc]

# --- Simulation ---------------------------------------------------------------
add_files -norecurse -fileset sim_1 [glob [file join $repo_dir sim *.sv]]
set_property top tb_mnist_classifier [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
# The testbench calls $finish after the 20th image.
set_property -name {xsim.simulate.runtime} -value {-all} -objects [get_filesets sim_1]

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

# --- Optional build -----------------------------------------------------------
if {[lsearch -exact $argv --build] >= 0} {
    launch_runs synth_1 -jobs $jobs
    wait_on_run synth_1
    if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { error "Synthesis failed" }

    launch_runs impl_1 -to_step write_bitstream -jobs $jobs
    wait_on_run impl_1
    if {[get_property PROGRESS [get_runs impl_1]] != "100%"} { error "Implementation failed" }

    open_run impl_1
    set rpt_dir [file join $repo_dir build reports]
    file mkdir $rpt_dir
    report_utilization    -file [file join $rpt_dir utilization_placed.rpt]
    report_timing_summary -file [file join $rpt_dir timing_summary_routed.rpt]
    report_power          -file [file join $rpt_dir power_routed.rpt]
    puts "Bitstream: [file join $proj_dir ${proj_name}.runs impl_1 driver.bit]"
    puts "Reports:   $rpt_dir"
}
