read_vcd /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PT_Power_sim/vectors/simv_320M_idle.vcd -strip_path tb/dut   
report_switching_activity
check_power
set_power_analysis_options -waveform_format out -waveform_output vcd -waveform_interval 1
update_power
report_power -cell > /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PT_Power_sim/rpt/simv_320M_idle_cell.rpt   
report_power > /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PT_Power_sim/rpt/simv_320M_idle.rpt   

