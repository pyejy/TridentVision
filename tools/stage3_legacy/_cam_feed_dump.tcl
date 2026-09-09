# cam_feed_dump.tcl - auto-generated (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd {a} {
    set s [mrd -force $a]
    if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { scan $h %x v; return $v}
    return -1
}
catch {stop}
after 300
puts "CAMFEED: dow input ..."
dow -data {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/multi_input.bin} 0x80000000
puts "CAMFEED: dow done, resume"
con
after 600
catch {stop}
after 200
puts "CAMFEED: dump input head (verify)"
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/in_head.bin} 0x80000000 128
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv2.0.2.bin} 0x82199140 1152
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv3.0.2.bin} 0x821AC340 5760
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv2.1.2.bin} 0x821B2F40 288
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv3.1.2.bin} 0x821B7BC0 1440
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv2.2.2.bin} 0x821B96C0 72
mrd -bin -file {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/cam_test/dumps_person/model.23.one2one_cv3.2.2.bin} 0x821BA9E0 360
set fm [rd 0x83F00004]
puts [format "CAMFEED: dump done, frm=%d" $fm]
con
