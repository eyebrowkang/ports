# Exercise the actual Portfile destroot phase with the real MacPorts runtime.
# This is a packaging-only check, not a Darwin installation or execution test.
package require macports
mportinit

if {[llength $argv] != 3} {
    error "usage: stage-port.tcl PORTDIR EXTRACTED_BUNDLE EMPTY_DESTROOT"
}
lassign $argv portdir source_dir stage_dir
set portdir [file normalize $portdir]
set source_dir [file normalize $source_dir]
set stage_dir [file normalize $stage_dir]
if {[file exists $stage_dir]} {
    error "stage directory must not already exist: $stage_dir"
}
set handle [mportopen file://${portdir}]
set worker [ditem_key $handle workername]

# No overrides of the platform gate. Run ONLY the staged-copy phase, not fetch,
# installation, activation, login, or any bundled executable.
interp eval $worker [list set worksrcpath $source_dir]
interp eval $worker [list set destroot $stage_dir]
interp eval $worker {
    set procname [lindex [info procs userproc-org.macports.destroot*] 0]
    if {$procname eq ""} {
        error "could not find custom destroot procedure"
    }
    $procname
}
mportclose $handle
puts "PASS: executed the Portfile destroot phase using MacPorts"
