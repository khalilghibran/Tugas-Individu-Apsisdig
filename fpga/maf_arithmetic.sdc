# Synopsys Design Constraints (SDC) — maf_arithmetic_fpga
# Student     : Khalil Ghibran (NIM 101032400220, Class TK-48-05)
# Target FPGA : Intel/Altera Cyclone V 5CGXFC7D6F27C6
# Clock       : 25.00 MHz (40.000 ns period, matching group project configuration)

create_clock -name CLOCK_25 -period 40.000 [get_ports {CLOCK_25}]

derive_clock_uncertainty

set_false_path -from [get_ports {KEY0_RST_N}]

set_input_delay  -clock CLOCK_25 -max 2.000 [get_ports {do_sub do_add oldest_sample[*] new_sample[*]}]
set_input_delay  -clock CLOCK_25 -min 0.000 [get_ports {do_sub do_add oldest_sample[*] new_sample[*]}]
set_output_delay -clock CLOCK_25 -max 2.000 [get_ports {sum[*]}]
set_output_delay -clock CLOCK_25 -min 0.000 [get_ports {sum[*]}]
