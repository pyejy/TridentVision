# _p3b_chk.tcl — P3b 板上判活：SCRATCH[0] 双采样 + SN_CYC(0x44A2801C) + PF_CYC[31] + 帧周期
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P3BCHK A: infer=[mrd -force 0x8C300000 1] sncyc=[mrd -force 0x44A2801C 1] pfcyc31=[mrd -force 0x8C30007C 1] period=[mrd -force 0x8C300060 1]"
con
after 3000
catch {stop}
after 200
puts "P3BCHK B: infer=[mrd -force 0x8C300000 1] sncyc=[mrd -force 0x44A2801C 1] pfcyc31=[mrd -force 0x8C30007C 1] period=[mrd -force 0x8C300060 1]"
con
exit
