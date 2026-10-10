report_timing -machine_readable -check_type hold -max_paths 100 > rpt/postCTStiming.mtarpt
report_timing -check_type hold -max_paths 100 > rpt/postCTStiming.rpt
load_timing_debug_report rpt/postCTStiming.mtarpt
highlight_timing_report -file rpt/postCTStiming.mtarpt -path "1 2 3 4 5" 
