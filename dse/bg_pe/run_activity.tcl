# Legal synthetic activity -> RTL SAIF -> annotate existing route checkpoint.
# Usage: run_activity.tcl routed_run_dir case a_zero_pct w_zero_pct w4|w8 ?samples?
# This is activity-annotated estimation, not post-route timing simulation.
set check_only [expr {[lindex $argv 0] eq "check_w4_saif"}]
set prepared [expr {$check_only || [lindex $argv 0] eq "prepared_w4"}]
if {$prepared && [llength $argv] == 4} {
    lassign $argv unused out name campaign
} elseif {!$prepared && [llength $argv] >= 5 && [llength $argv] <= 6} {
    lassign $argv out name az wz mode samples
    if {$samples eq ""} { set samples 4096 }
} else {
    error "Usage: run_activity.tcl routed_run_dir case a_zero_pct w_zero_pct w4|w8 ?samples?"
}
set out [file normalize $out]
set here [file dirname [file normalize [info script]]]
set root [file normalize [file join $here ../..]]
set generated [file join $here out generated]
set helper [file join $here activity.py]
if {$prepared} {
    set activity [file join $campaign $name]
    set generated $activity
} else {
    set activity [string trim [exec python3 $helper $out $name $az $wz $mode --samples $samples]]
}
set f [open [file join $activity run.args] r]
lassign [read $f] period sample_count core
close $f
set saif [file join $activity activity.saif]
if {!$check_only} {
    create_project -force activity_sim [file join $activity project] -part xc7vx690tffg1761-2
    add_files [glob [file join $root rtl bg_pe *.sv]]
    if {[string match bg8_* $name]} {
        add_files [glob [file join $root dse dsp_packing dsp *.sv]]
        foreach source [glob [file join $root dse dsp_packing *.sv]] {
            if {![string match tb_* [file tail $source]]} { add_files $source }
        }
    }
    add_files [file join $generated ${name}.sv]
    if {$core ne "-"} { add_files [file join $generated ${core}.sv] }
    add_files -fileset sim_1 [file join $activity tb_activity.sv]
    set_property top tb_activity [get_filesets sim_1]
    set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
    set_property xsim.elaborate.debug_level all [get_filesets sim_1]
    update_compile_order -fileset sim_1
    launch_simulation -mode behavioral
    # Open the campaign window between the last warmup rising edge and the
    # falling edge which drives the first measured input.
    if {$prepared} {
        run [expr {63.75*$period}] ns
    } else {
        run [expr {64*$period}] ns
    }
    open_saif $saif
    # Enumerate the DUT subtree in bounded chunks. One recursive get_objects
    # over an array of hundreds of tile instances costs tens of minutes in
    # Vivado 2018.3, while per-instance recursion takes about 25 ms. Leaf
    # children produce one empty-pattern warning each, so cap that message.
    catch {set_msg_config -id {Simtcl 6-168} -limit 1}
    set pending {}
    set scope /tb_activity/dut
    if {$name eq "bg4_a8c256_r2c3_g_hold"} {
        # The isolation wrapper adds a level above the large generated array.
        # Record wrapper nets, then enumerate the array one tile at a time.
        log_saif [get_objects -n $scope/*]
        append scope /array
    }
    foreach child [get_objects -n $scope/*] {
        lappend pending $child
        if {[catch {get_objects -r $child/*} subtree]} { continue }
        foreach object $subtree { lappend pending $object }
        if {[llength $pending] >= 20000} {
            log_saif $pending
            set pending {}
        }
    }
    if {[llength $pending]} { log_saif $pending }
    run [expr {$sample_count*$period}] ns
    close_saif
    close_sim
    close_project
}
open_checkpoint [file join $out $name route.dcp]
set unmatched [expr {$check_only ? "saif_annotation_resume.rpt" : "saif_annotation.rpt"}]
read_saif -strip_path tb_activity/dut -out_file [file join $activity $unmatched] $saif
if {!$check_only} { report_power -file [file join $activity power_saif.rpt] }
if {$prepared} {
    set inputs [get_nets -of_objects [get_ports -filter {DIRECTION == IN}]]
    if {![llength $inputs]} { error "No connected input nets in $name" }
    report_switching_activity -file [file join $activity input_activity.rpt] $inputs
    foreach bus {d w} {
        set port [get_ports [format {%s[0]} $bus]]
        set nets [get_nets -of_objects $port]
        if {![llength $nets]} { error "No connected net for ${bus}\[0\] in $name" }
        set activity_report [report_switching_activity -return_string $nets]
        puts $activity_report
        if {![regexp -nocase {\((S|SAIF)\)} $activity_report]} {
            error "No SAIF toggle-rate annotation for $port; inspect read_saif output"
        }
    }
}
close_design
if {!$prepared} {
    puts [exec python3 $helper $out $name $az $wz $mode --samples $samples --finish]
}
puts "Inspect saif_annotation.rpt and power confidence before interpreting savings."
