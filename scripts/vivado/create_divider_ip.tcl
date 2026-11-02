# AMD PG151 v5.1: explicit High_Radix selection, never silently radix-2.
# Source after create_project. Produces vc709_divider for npu_divider_ip.v.
proc chipds_create_divider_ip {} {
    create_ip -name div_gen -vendor xilinx.com -library ip -version 5.1 -module_name vc709_divider
    set ip [get_ips vc709_divider]
    set_property -dict [list \
        CONFIG.Algorithm_type {High_Radix} \
        CONFIG.dividend_and_quotient_width {50} \
        CONFIG.divisor_width {50} \
        CONFIG.remainder_type {Fractional} \
        CONFIG.fractional_width {8} \
        CONFIG.operand_sign {Signed} \
        CONFIG.flowcontrol {Blocking} \
        CONFIG.outtready {true} \
        CONFIG.aresetn {true} \
        CONFIG.latency_configuration {Automatic}] $ip
    if {[get_property CONFIG.Algorithm_type $ip] ne "High_Radix"} {
        error "Divider must be High_Radix; refusing an implicit backend change"
    }
    generate_target all $ip
    export_ip_user_files -of_objects $ip -no_script -sync -force -quiet
}
