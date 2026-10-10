proc placeMem {startX startY spaceX spaceY} {
	set weight_mem_list_c0 {Weight_SRAM_model0/Weight_SRAM_0 Weight_SRAM_model1/Weight_SRAM_0 Weight_SRAM_model2/Weight_SRAM_0 Weight_SRAM_model3/Weight_SRAM_0}
	set weight_mem_list_c1 {Weight_SRAM_model4/Weight_SRAM_0  Weight_SRAM_model5/Weight_SRAM_0  Weight_SRAM_model6/Weight_SRAM_0  Weight_SRAM_model7/Weight_SRAM_0}
	set input_mem_list { input_SRAM0/Input_SRAM_0  input_SRAM1/Input_SRAM_0 }
	set EDA_mem_list {EDA_SRAM0/EDA_SRAM_0  EDA_SRAM1/EDA_SRAM_0 }
	
	set INPUTY [dbGet [dbget top.insts.name input_SRAM0/Input_SRAM_0 -p].box_sizey]
	set designBoundx 160
	set designBoundy 240
	set n 0
	set x [expr $startX + $designBoundx]
	set y [expr $startY + $designBoundy]
	foreach i $weight_mem_list_c0 {
		set instX [dbGet [dbget top.insts.name $i -p].box_sizex]
		set instY [dbGet [dbget top.insts.name $i -p].box_sizey]
		
		placeInstance $i $x $y -fixed R0
		incr n
		set y [expr $y + $instY + $spaceY]
	}

	set y [expr $startY + $designBoundy]
	set x [expr 1000 - $startX - $designBoundx - $instX]
	foreach i $weight_mem_list_c1 {
		set instX [dbGet [dbget top.insts.name $i -p].box_sizex]
		set instY [dbGet [dbget top.insts.name $i -p].box_sizey]
		placeInstance $i $x $y -fixed MY
		incr n
		set y [expr $y + $instY + $spaceY]
	}
	
	set EDA_SRAM_margin 0
	set instX [dbGet [dbget top.insts.name EDA_SRAM0/EDA_SRAM_0 -p].box_sizex]
	set instY [dbGet [dbget top.insts.name EDA_SRAM1/EDA_SRAM_0 -p].box_sizey]
	set EDAY [dbGet [dbget top.insts.name EDA_SRAM1/EDA_SRAM_0 -p].box_sizey]
	# set y [expr 2000 - $instY - $designBoundy]
	set x [expr $startX + $designBoundx + $EDA_SRAM_margin]
	placeInstance EDA_SRAM0/EDA_SRAM_0 $x $y -fixed R0
	set x [expr 1000 - $startX - $designBoundx - $instX - $EDA_SRAM_margin]
	placeInstance EDA_SRAM1/EDA_SRAM_0 $x $y -fixed MY

	set INPUT_SRAM_margin 200
	set INPUT_SRAM_margin_Y [expr $EDAY - $INPUTY]
	set instX [dbGet [dbget top.insts.name input_SRAM0/Input_SRAM_0 -p].box_sizex]
	set instY [dbGet [dbget top.insts.name input_SRAM0/Input_SRAM_0 -p].box_sizey]
	set y [expr $y + $INPUT_SRAM_margin_Y]
	set x [expr $startX + $designBoundx + $INPUT_SRAM_margin]
	placeInstance input_SRAM0/Input_SRAM_0 $x $y -fixed R0
	set x [expr 1000 - $startX - $designBoundx - $instX - $INPUT_SRAM_margin]
	placeInstance input_SRAM1/Input_SRAM_0 $x $y -fixed MY

}
