# _p3c_chk.tcl — P3c 板上判活：SCRATCH[0] 双采样 + TK_CYC(0x44A3001C)/TK_CTRL + SN_CYC + 帧周期/finish 跨度
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P3CCHK A: infer=[mrd -force 0x8C300000 1] tkcyc=[mrd -force 0x44A3001C 1] tkctrl=[mrd -force 0x44A30000 1] sncyc=[mrd -force 0x44A2801C 1] period=[mrd -force 0x8C300060 1] finspan=[mrd -force 0x8C30005C 1]"
con
after 3000
catch {stop}
after 200
puts "P3CCHK B: infer=[mrd -force 0x8C300000 1] tkcyc=[mrd -force 0x44A3001C 1] tkctrl=[mrd -force 0x44A30000 1] sncyc=[mrd -force 0x44A2801C 1] period=[mrd -force 0x8C300060 1] finspan=[mrd -force 0x8C30005C 1]"
con
exit
