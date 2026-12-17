# Run in an empty directory for the IP generation and wrapper smoke test.
create_project probe . -part xc7vx690tffg1761-2
source [file join [file dirname [file normalize [info script]]] gen_ip.tcl]
puts GENERATED_OK
