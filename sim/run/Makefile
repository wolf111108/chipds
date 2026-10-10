
ifdef t
tc_name = tc_$(t)
else
tc_name = tc_00_000
endif

OUTPUT = simv
VPD_NAME = +vpdfile+${OUTPUT}.vpd

##------------------------------------------------------------------------------
## C Source Files
##------------------------------------------------------------------------------
CFILE := ../../alg/src/C_rm.c
#CFILE +=

#COPTS := -ccargs -lm -DUVM_RM_MODEL
COPTS += -CFLAGS -lm
COPTS += -CFLAGS -DUVM_RM_MODEL
COPTS += -CFLAGS -std=c99

##------------------------------------------------------------------------------
## Test Bench Files
##------------------------------------------------------------------------------
TFILE :=
TFILE += ../ben/top/test.svh
TFILE += ../ben/vip/clk_vip/clk_vip_if.sv
TFILE += ../ben/vip/clk_vip/clk_vip_cfg.sv
TFILE += ../ben/vip/clk_vip/clk_vip_lib.sv
TFILE += ../ben/vip/clk_vip/clk_vip_mst.sv
TFILE += ../ben/vip/rst_vip/rst_vip_if.sv
TFILE += ../ben/vip/rst_vip/rst_vip_cfg.sv
TFILE += ../ben/vip/rst_vip/rst_vip_lib.sv
TFILE += ../ben/vip/rst_vip/rst_vip_mst.sv
TFILE += ../ben/vip/dut_vip/vip_dut_if.sv
TFILE += ../ben/vip/dut_vip/vip_dut_pkg.sv
TFILE += ../ben/top/tb.sv
TFILE += ../ben/top/tb_env.sv
TFILE += ../ben/top/test.sv
TFILE += ../ben/tcs/tc_base.sv
TFILE += ../ben/tcs/tc_00_000.sv

##------------------------------------------------------------------------------
## Design Files
##------------------------------------------------------------------------------

DFILE :=
DFILE += ../../rtl/config1.v

DFILE += ../../rtl/Controller.v
DFILE += ../../rtl/DAA.v
DFILE += ../../rtl/Digit_ACC.v
DFILE += ../../rtl/Digit_Sparsity_Exploiting_Engine.v
DFILE += ../../rtl/Address_Router.v
DFILE += ../../rtl/EDA_generator.v
DFILE += ../../rtl/EAD_mux.v
DFILE += ../../rtl/ITSB.v
DFILE += ../../rtl/digit_sparsity_detector.v
DFILE += ../../rtl/Input_SRAM_wr_controller.v
DFILE += ../../rtl/quantizer.v
DFILE += ../../rtl/DAA_ha.v

DFILE += ../../rtl/Weight_SRAM_controller.v
DFILE += ../../rtl/sram_combo_512x64.v
DFILE += ../../rtl/sram_combo_512x128.v
DFILE += ../../rtl/sram_combo_1024x128.v

DFILE += ../../rtl/input_init_buffer.v
DFILE += ../../rtl/weight_init_buffer.v

DFILE += ../../rtl/Accelerator_top.v
DFILE += ../../rtl/rst_sync.v


LFILE :=
LFILE += -v ../../rtl/ts1n28hpcuhdhvtb512x64m4sb_170b_ff0p99v0c.v
LFILE += -v ../../rtl/ts1n28hpcuhdhvtb512x128m4sb_170b_ff0p99v0c.v
LFILE += -v ../../rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v
LFILE += -v ../tcbn28hpcbwp12t30p140.v
##------------------------------------------------------------------------------
## general options
##------------------------------------------------------------------------------

OPTS :=
ifdef w
OPTS += +define+WAVES
endif
OPTS += +define+no_warning

##------------------------------------------------------------------------------
## irun options
##------------------------------------------------------------------------------

IRUN_OPTS  =
IRUN_OPTS += +define+IRUN
IRUN_OPTS += -access +rwc
IRUN_OPTS += -timescale 1ns/1ns
IRUN_OPTS += -incdir ../../rtl
IRUN_OPTS += -incdir ../ben/vip/dut_vip
IRUN_OPTS += -nohistory
IRUN_OPTS += +fsmdebug
IRUN_OPTS += -input ../scr/probe.tcl
IRUN_OPTS += -uvm
IRUN_OPTS += +UVM_NO_RELNOTES
IRUN_OPTS += +UVM_TESTNAME=$(tc_name)
IRUN_OPTS += -l $(tc_name).irun.log

ifdef cov
#IRUN_OPTS += -covdesign dut_top
#IRUN_OPTS += -covdut	dut_top
IRUN_OPTS += -covoverwrite
IRUN_OPTS += -coverage all
IRUN_OPTS += -covtest $(tc_name)
endif

#--------------------------------------------------------------------------------
#	vcs options
#--------------------------------------------------------------------------------
VCS_OPTS  =
VCS_OPTS += -timescale=1ns/1ns
VCS_OPTS += +define+VCS
VCS_OPTS += +nospecify
VCS_OPTS += +notimingcheck

#VCS_OPTS += +libext+.vh+.h
#VCS_OPTS += +vcs+initreg+random
VCS_OPTS += +incdir+../../rtl
VCS_OPTS += +incdir+../ben/vip/dut_vip
VCS_OPTS += -debug_pp
VCS_OPTS += -ntb_opts uvm
VCS_OPTS += -sverilog
VCS_OPTS += +v2k
VCS_OPTS += +UVM_TESTNAME=$(tc_name)
VCS_OPTS += -R 
VCS_OPTS += -l $(tc_name).vcs.log
VCS_OPTS += +vpdfile+${OUTPUT}.vpd
VCS_OPTS += +define+DUMP_VPD

##------------------------------------------------------------------------------
## hal option
##------------------------------------------------------------------------------
HAL_OPTS :=
HAL_OPTS += -TOP Accelerator_top
HAL_OPTS += -BB_CELLDEFINE
HAL_OPTS += -DEFINE ASIC
#HAL_OPTS += -DESIGN_INFO ../scr/design_info
#HAL_OPTS += -RULEFILE ../scr/hal.rulefile
HAL_OPTS += -INCDIR ../../rtl
HAL_OPTS += -NOCHECK NOBLKN
HAL_OPTS += -NOCHECK STYVAL 
HAL_OPTS += -NOCHECK ALOWID
HAL_OPTS += -NOCHECK DFDRVS
HAL_OPTS += -NOCHECK DNGLEL
HAL_OPTS += -NOCHECK LRGOPR
HAL_OPTS += -NOCHECK POIASG
HAL_OPTS += -NOCHECK SYNASN
HAL_OPTS += -NOCHECK TPOUNR
HAL_OPTS += -NOCHECK DALIAS
HAL_OPTS += -NOCHECK BADFSM
HAL_OPTS += -NOCHECK TRNMBT
HAL_OPTS += -NOCHECK EXTFSM
HAL_OPTS += -NOCHECK LCVARN
HAL_OPTS += -NOCHECK ATLGLC
HAL_OPTS += -NOCHECK DIFCLK
HAL_OPTS += -NOCHECK DIFRST
HAL_OPTS += -NOCHECK NUMSUF
HAL_OPTS += -NOCHECK CDWARN
HAL_OPTS += -NOCHECK SYNPRT
HAL_OPTS += -NOCHECK NBGEND
HAL_OPTS += -NOCHECK MXTSBC
HAL_OPTS += -NOCHECK MAXLEN
HAL_OPTS += -NOCHECK NOTECH

all : irun

hal :
	hal $(HAL_OPTS) $(DFILE) 

irun :
	irun $(IRUN_OPTS) $(OPTS) $(COPTS) $(CFILE) $(DHEAD) $(TFILE) $(DFILE) $(LFILE)

vcs : 
	vcs $(VCS_OPTS) $(OPTS) $(COPTS) $(CFILE) $(DHEAD) $(TFILE) $(DFILE) $(LFILE)
shm :
	simvision -WAVES test.shm &


CM = -cm line+cond+fsm+branch+tgl
CM_NAME = -cm_name $(OUTPUT)
CM_DIR = -cm_dir ./$(OUTPUT).vdb
SIM = ./${OUTPUT} 				\
	$(CM)  $(CM_NAME) $(CM_DIR)	\
	${VPD_NAME} -l ${OUTPUT}.log 

sim:
	${SIM}

vpd :
	dve -vpd ${OUTPUT}.vpd &

imc :
	imc -initcmd "merge cov_work/scope/tc* -overwrite -out tc_all" &

clean :
	rm -fr xcelium.d xrun* hal* tc*log test.shm .simvision csrc* simv.vpd
