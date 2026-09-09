# _p3a_chk.tcl — P3a 板上判活：SCRATCH[0]/[13]/[22]/[24] 双采样
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P3ACHK A: infer=[mrd -force 0x8C300000 1] pfcyc=[mrd -force 0x8C300034 1] jobs=[mrd -force 0x8C300058 1] period=[mrd -force 0x8C300060 1]"
con
after 3000
catch {stop}
after 200
puts "P3ACHK B: infer=[mrd -force 0x8C300000 1] pfcyc=[mrd -force 0x8C300034 1] jobs=[mrd -force 0x8C300058 1] period=[mrd -force 0x8C300060 1]"
con
exit
