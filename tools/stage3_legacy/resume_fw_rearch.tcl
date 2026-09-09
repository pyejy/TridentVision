# resume_fw_rearch.tcl - fast fw restart without DDR re-preload (assets persist)
# Usage: python run_xsct.py resume_fw_rearch.tcl resume_fw_out.txt
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "stage3_fw.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
dow $ELF
puts "RESUME: vectors = [mrd -force 0x00000000 2]"
con
puts "RESUME: fw restarted (ELF only, DDR assets untouched)"
