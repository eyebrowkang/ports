# Exercise actual extract/destroot without executing the Darwin binary.
package require macports
mportinit
if {[llength $argv] != 3} {
    error "usage: stage-buildx.tcl PORTDIR BINARY EMPTY_WORKDIR"
}
lassign $argv portdir binary stage
set handle [mportopen file://[file normalize $portdir]]
set worker [ditem_key $handle workername]
set stage [file normalize $stage]
interp eval $worker [list set worksrcpath ${stage}/src]
interp eval $worker [list set distpath [file dirname [file normalize $binary]]]
interp eval $worker [list set distfiles [file tail $binary]]
interp eval $worker [list set destroot ${stage}/destroot]
interp eval $worker {
    foreach phase {extract destroot} {
        set procname [lindex [info procs userproc-org.macports.${phase}*] 0]
        if {$procname eq ""} { error "missing custom $phase procedure" }
        $procname
    }
}
mportclose $handle
puts "PASS: executed Buildx extract/destroot using MacPorts"
