set proj [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_project $proj
open_bd_design [get_files *.bd]
set c [get_bd_cells /lmb_bram]
puts "ADDRCHK: type=[get_property VLNV $c]"
foreach p [lsort [list_property $c CONFIG.*]] {
    if {[string match -nocase *depth* $p] || [string match -nocase *width* $p] || [string match -nocase *size* $p] || [string match -nocase *byte* $p]} {
        puts "ADDRCHK: $p=[get_property $p $c]"
    }
}
close_project
