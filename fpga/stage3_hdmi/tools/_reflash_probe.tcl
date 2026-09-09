connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f "../vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit"
puts "PROBE: fpga 重烧完成"
after 500
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "PROBE: cam_pwr [mwr -force 0x44A00044 0x3]"
puts "PROBE R090 =[mrd -force 0x44A00090 1]"
puts "PROBE R094 =[mrd -force 0x44A00094 1]"
puts "PROBE R08C =[mrd -force 0x44A0008C 1]"
exit
