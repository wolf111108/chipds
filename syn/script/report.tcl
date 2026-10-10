set check_design_file check_design.rpt
set report_cell_file report_cell.rpt
set report_timing_file report_timing.rpt
set report_qor_file report_qor.rpt
set report_power_file report_power.rpt

check_design > "${SYN_ROOT_PATH}/log/$check_design_file"
report_cell > "${SYN_ROOT_PATH}/log/${report_cell_file}"
#report_timing -nets -path full -delay max -max_path 100 -scenarios [all_scenarios] > "${SYN_ROOT_PATH}/log/${report_timing_file}"
#report_timing -nets -path full -delay max -max_path 100 > "${SYN_ROOT_PATH}/log/${report_timing_file}"
#report_timing -nets -path full -delay max -max_path 100 -scenarios ssg0p81v125c > "${SYN_ROOT_PATH}/log/${report_timing_file}"
report_timing -nets -path full -max_path 100 -scenarios ssg0p81v125c -delay_type min > "${SYN_ROOT_PATH}/log/${report_timing_file}"
report_qor > "${SYN_ROOT_PATH}/log/${report_qor_file}"
report_power -scenarios [all_scenarios] > "${SYN_ROOT_PATH}/log/${report_power_file}"

echo "report generate finished"
