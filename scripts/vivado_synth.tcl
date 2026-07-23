# Out-of-context synthesis for softmax_bf16.
# Usage:
#   vivado -mode batch -source scripts/vivado_synth.tcl
# Optional environment variables:
#   FPGA_PART=xck26-sfvc784-2LV-c  SOFTMAX_MAX_LEN=256
#   SOFTMAX_TOP=softmax_axis_kv260

set script_dir  [file dirname [file normalize [info script]]]
set project_dir [file normalize [file join $script_dir ..]]
set output_dir  [file join $project_dir outputs vivado]
file mkdir $output_dir

if {[info exists ::env(FPGA_PART)]} {
    set fpga_part $::env(FPGA_PART)
} else {
    set fpga_part "xck26-sfvc784-2LV-c"
}

if {[info exists ::env(SOFTMAX_TOP)]} {
    set top_name $::env(SOFTMAX_TOP)
} else {
    set top_name "softmax_axis_kv260"
}

if {[info exists ::env(SOFTMAX_MAX_LEN)]} {
    set max_len $::env(SOFTMAX_MAX_LEN)
} else {
    set max_len 256
}

read_verilog -sv [file join $project_dir rtl unsigned_divider.sv]
read_verilog -sv [file join $project_dir rtl softmax_exp_approx.sv]
read_verilog -sv [file join $project_dir rtl softmax_bf16.sv]
read_verilog -sv [file join $project_dir rtl softmax_axis_kv260.sv]
read_xdc [file join $project_dir constraints softmax_ooc.xdc]

synth_design -top $top_name -part $fpga_part -generic MAX_LEN=$max_len
opt_design

report_utilization -file [file join $output_dir utilization_synth.rpt]
report_timing_summary -delay_type max -max_paths 20 \
    -file [file join $output_dir timing_synth.rpt]
report_high_fanout_nets -timing -load_types -max_nets 20 \
    -file [file join $output_dir high_fanout_synth.rpt]
write_checkpoint -force [file join $output_dir softmax_bf16_synth.dcp]

puts "Softmax synthesis complete"
puts "Part: $fpga_part"
puts "Top: $top_name"
puts "MAX_LEN: $max_len"
puts "Reports: $output_dir"
