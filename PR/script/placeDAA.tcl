proc placeDAA {startX startY spaceX spaceY} {
	set DAA_list {DAA0 DAA1 DAA2 DAA3 DAA4 DAA5 DAA6 DAA7 DAA8 DAA9 DAA10 DAA11 DAA12 DAA13 DAA14 DAA15}
	set DAA_boxX 120
	set DAA_boxY 200

	set designBoundx 100
	set designBoundy 100

	set x1 [expr $startX + $designBoundx]
	set x2 [expr $x1 + $DAA_boxX]
	set y1 [expr $startY + $designBoundx]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA0 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA2 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA4 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA6 $x1 $y1 $x2 $y2

	set x1 [expr $x2 + $spaceX]
	set x2 [expr $x1 + $DAA_boxX]
	set y1 [expr $startY + $designBoundx]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA1 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA3 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA5 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA7 $x1 $y1 $x2 $y2

	set x1 [expr 1000 - $designBoundx - $DAA_boxX - $startX]
	set x2 [expr $x1 + $DAA_boxX]
	set y1 [expr $startY + $designBoundx]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA8 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA10 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA12 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA14 $x1 $y1 $x2 $y2

	set x2 [expr $x1 - $spaceX]
	set x1 [expr $x2 - $DAA_boxX]
	set y1 [expr $startY + $designBoundx]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA9 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA11 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA13 $x1 $y1 $x2 $y2
	set y1 [expr $y2 + $spaceY]
	set y2 [expr $y1 + $DAA_boxY]
	setObjFPlanBox Module DAA15 $x1 $y1 $x2 $y2
}
