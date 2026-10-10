proc placeMembyName {startX startY spaceX spaceY} {
	set weight_mem_list {Weight_SRAM_model0/Weight_SRAM_0 Weight_SRAM_model1/Weight_SRAM_0 Weight_SRAM_model2/Weight_SRAM_0 Weight_SRAM_model3/Weight_SRAM_0 Weight_SRAM_model4/Weight_SRAM_0  Weight_SRAM_model5/Weight_SRAM_0  Weight_SRAM_model6/Weight_SRAM_0  Weight_SRAM_model7/Weight_SRAM_0}
	
	set num 4
	set designBoundx 75
	set designBoundy 75
	set n 0
	set x [expr $startX + $designBoundx]
	set y [expr $startY + $designBoundy]
	foreach i $weight_mem_list {
		set instX [dbGet [dbget top.insts.name $i -p].box_sizex]
		set instY [dbGet [dbget top.insts.name $i -p].box_sizey]
		placeInstance $i $x $y -placed
		incr n
		if {$n % $num == 0} {
			set x [expr $x + $instX + $spaceX] 
			set y [expr $startY + $designBoundy]
		} else {
			set y [expr $y + $instY + $spaceY]
		}
	}
}
