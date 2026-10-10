all : run

.PHONY: clean run

run :
	dc_shell-t -f ../scr/dc.tcl | tee dc.log

clean :
	rm -fr DcTmpDir *log *svf
