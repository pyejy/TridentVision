connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set T0 [clock milliseconds]
for {set i 0} {$i < 5} {incr i} {
    catch {stop}
    after 5
    set pc [rrd pc]
    puts "PC $i [clock milliseconds] $pc"
    catch {resume}
    after 100
}
puts "PROBE_DONE span=[expr {[clock milliseconds]-$T0}]ms"
exit
