# Package the Softmax AXI4-Stream wrapper as reusable Vivado IP for KV260.
# Run from the project root:
#   vivado -mode batch -source scripts/package_ip_kv260.tcl

set script_dir  [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
set build_dir   [file join $project_dir work vivado_ip_project]
set ip_root     [file join $project_dir outputs ip_repo softmax_axis_kv260_1_0]
file mkdir $build_dir
file mkdir $ip_root

create_project -force softmax_ip $build_dir -part xck26-sfvc784-2LV-c
add_files [list \
    [file join $project_dir rtl unsigned_divider.sv] \
    [file join $project_dir rtl softmax_exp_approx.sv] \
    [file join $project_dir rtl softmax_bf16.sv] \
    [file join $project_dir rtl softmax_axis_kv260.sv]]
set_property top softmax_axis_kv260 [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_root -vendor user.org -library attention \
    -taxonomy /UserIP -import_files -set_current true -force
set core [ipx::current_core]
set_property name softmax_axis_kv260 $core
set_property display_name {KV260 bf16 AXI4-Stream Softmax} $core
set_property description {Row-wise bf16 Softmax accelerator for Llama Attention} $core
set_property version 1.0 $core

ipx::infer_bus_interface aclk xilinx.com:signal:clock_rtl:1.0 $core
ipx::infer_bus_interface aresetn xilinx.com:signal:reset_rtl:1.0 $core
ipx::infer_bus_interface s_axis xilinx.com:interface:axis_rtl:1.0 $core
ipx::infer_bus_interface m_axis xilinx.com:interface:axis_rtl:1.0 $core
ipx::associate_bus_interfaces -busif s_axis -clock aclk $core
ipx::associate_bus_interfaces -busif m_axis -clock aclk $core

set reset_if [ipx::get_bus_interfaces aresetn -of_objects $core]
if {[llength $reset_if] != 0} {
    set_property POLARITY ACTIVE_LOW [ipx::get_bus_parameters POLARITY -of_objects $reset_if]
}

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity -quiet $core
ipx::save_core $core
close_project

puts "Packaged KV260 Softmax IP: $ip_root"
