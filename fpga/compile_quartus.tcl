# Quartus Prime full compilation & STA flow script
# Run with: quartus_sh -t compile_quartus.tcl
package require ::quartus::flow

cd [file dirname [file normalize [info script]]]
set project maf_arithmetic_fpga
set started [clock seconds]
project_open $project
set failed [catch {execute_flow -compile} reason]
if {!$failed && [catch {execute_module -tool pow} power_reason]} {
    post_message -type warning "Power Analyzer unavailable or failed: $power_reason"
}
project_close

# Keep native Quartus output intact. Archive only this run's report files.
set archive [file join .. results fpga quartus_$started]
file mkdir $archive
foreach path [glob -nocomplain output_files/$project.*.rpt output_files/$project.*.summary] {
    if {[file mtime $path] >= $started} {
        file copy $path $archive
    }
}
if {$failed} { error "Quartus compilation failed: $reason" }
foreach stage {flow fit sta} {
    if {![file isfile [file join $archive $project.$stage.rpt]]} {
        error "Missing current Quartus $stage report in $archive"
    }
}
puts "Quartus reports: [file normalize $archive]"
