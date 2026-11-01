# Invoke from anywhere with make -C <repo>/sim_v2 <target>.
PYTHON ?= python3
SIM ?= vcs
RTL_SIM ?= iverilog
SEED ?= 1
TEST ?= v2_pot_quantizer_test
TARGET ?= units
P ?= 8
C ?= 256
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
RUN := $(PYTHON) $(ROOT)/sim_v2/run.py

.PHONY: help list models quant core lint uvm system dsp bram regress
help:
	@echo 'Targets: list models quant core lint uvm system dsp bram regress'
	@echo 'Example: make -C sim_v2 uvm SIM=vcs TEST=v2_operand_join_test SEED=7'
	@echo 'Lint needs UVM_HOME and pyslang; quant needs iverilog/vvp.'
list:
	$(RUN) list
models:
	$(RUN) models
quant:
	$(RUN) quant --rtl-sim $(RTL_SIM) --seed $(SEED) --check-checker
core:
	$(RUN) core --rtl-sim $(RTL_SIM) --seed $(SEED) --p $(P) --c $(C) --check-checker
lint:
	$(RUN) lint --target all --p $(P) --c $(C)
uvm:
	$(RUN) uvm --sim $(SIM) --target $(TARGET) --test $(TEST) --seed $(SEED) --p $(P) --c $(C)
system:
	$(RUN) uvm --sim $(SIM) --target system --test v2_system_smoke_test --seed $(SEED) --p $(P) --c $(C)
bram:
	$(RUN) bram --rtl-sim $(RTL_SIM) --seed $(SEED) --p $(P) --c $(C) --check-checker
dsp:
	$(RUN) dsp --rtl-sim $(RTL_SIM)
regress:
	$(PYTHON) $(ROOT)/sim_v2/scripts/regress.py --suite portable --rtl-sim $(RTL_SIM)

