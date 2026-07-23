# KV260 Softmax target clock: 200 MHz
create_clock -name softmax_clk -period 5.000 [get_ports aclk]

set_false_path -from [get_ports aresetn]