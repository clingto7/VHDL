# Run with Questa from the project directory: do sim/run.do
# Use "do sim/run.do true" to simulate the default 12 MHz/40 ms timing.
if {[batch_mode]} {
	onerror {quit -code 1}
	onbreak {quit -code 1}
}
set board_timing false
if {[info exists 1]} {
	set board_timing $1
}

set project_dir [pwd]
set sim_dir [file join $project_dir sim output]
file mkdir $sim_dir
set sim_library [file join $sim_dir work]
if {![file isdirectory $sim_library]} {
	vlib $sim_library
}
vcom -93 -work $sim_library [file join $project_dir rtl key_debounce.vhd]
vcom -93 -work $sim_library [file join $project_dir rtl lab1_keypad.vhd]
vcom -93 -work $sim_library [file join $project_dir sim tb_lab1_keypad.vhd]

set wave_file [file join $sim_dir keys.wlf]
if {$board_timing} {
	set wave_file [file join $sim_dir board_timing.wlf]
}
vsim -t 1ps -voptargs=+acc -lib $sim_library -wlf $wave_file -gBOARD_TIMING=$board_timing tb_lab1_keypad
set BreakOnAssertion 3
log /tb_lab1_keypad/core_key_n /tb_lab1_keypad/matrix_pressed /tb_lab1_keypad/matrix_row
log /tb_lab1_keypad/matrix_col /tb_lab1_keypad/seg_1 /tb_lab1_keypad/seg_2
log /tb_lab1_keypad/dut/frame_ready /tb_lab1_keypad/dut/core_changed /tb_lab1_keypad/dut/matrix_changed
if {[batch_mode] == 0} {
	add wave /tb_lab1_keypad/core_key_n /tb_lab1_keypad/matrix_pressed /tb_lab1_keypad/matrix_row
	add wave /tb_lab1_keypad/matrix_col /tb_lab1_keypad/dut/core_changed /tb_lab1_keypad/dut/matrix_changed
	add wave -radix hexadecimal /tb_lab1_keypad/seg_1 /tb_lab1_keypad/seg_2
}
run -all
