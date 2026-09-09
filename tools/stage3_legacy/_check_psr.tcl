open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
puts "PSRCHK: == proc_sys_reset_0 全部 CONFIG =="
foreach p [list_property [get_bd_cells proc_sys_reset_0] CONFIG.*] {
    set v [get_property $p [get_bd_cells proc_sys_reset_0]]
    if {$v ne ""} { puts "PSRCHK: $p = $v" }
}
puts "PSRCHK: aux_reset_in 驱动 = [get_bd_nets -quiet -of_objects [get_bd_pins proc_sys_reset_0/aux_reset_in]]"
puts "PSRCHK: aux_reset_in 默认值 = [get_property CONFIG.VALUE [get_bd_pins proc_sys_reset_0/aux_reset_in]]"
close_project
exit
