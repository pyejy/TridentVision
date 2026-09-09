set proj [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_project $proj
open_bd_design [get_files *.bd]
puts "ADDRCHK: spaces = [get_bd_addr_spaces]"
foreach sp [get_bd_addr_spaces] {
    foreach seg [get_bd_addr_segs -of_objects $sp] {
        puts "ADDRCHK: $sp -> $seg offset=[get_property OFFSET $seg] range=[get_property RANGE $seg]"
    }
}
close_project
