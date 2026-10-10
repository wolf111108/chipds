#createPGPin -geom M10 900 579 1000 584 CVDD
#createPGPin -geom M10 900 502 1000 507 CVSS

# GNC rule
globalNetConnect CVDD -type pgpin -pin VDD -inst * -module {}
globalNetConnect CVSS -type pgpin -pin VSS -inst * -module {}
globalNetConnect CVDD -type tiehi -inst * -module {}
globalNetConnect CVSS -type tielo -inst * -module {}

setAddRingMode -ring_target default -extend_over_row 0 -ignore_rows 0 -avoid_short 0 -skip_crossing_trunks none -stacked_via_top_layer AP -stacked_via_bottom_layer M1 -via_using_exact_crossover_size 1 -orthogonal_only true -skip_via_on_pin {  standardcell } -skip_via_on_wire_shape {  noshape }
addRing -nets {CVDD CVSS} -type core_rings -follow core -layer {top M9 bottom M9 left M10 right M10} -width {top 4 bottom 4 left 4 right 4} -spacing {top 2 bottom 2 left 2 right 2} -offset {top 2 bottom 2 left 2 right 2} -center 0 -threshold 0 -jog_distance 0 -snap_wire_center_to_grid None

setAddStripeMode -ignore_block_check false -route_over_rows_only false -rows_without_stripes_only false -extend_to_closest_target none -stop_at_last_wire_for_area false -partial_set_thru_domain false -ignore_nondefault_domains false -trim_antenna_back_to_shape none -spacing_type edge_to_edge -spacing_from_block 0 -stripe_min_length stripe_width -stacked_via_top_layer M10 -stacked_via_bottom_layer M1 -via_using_exact_crossover_size false -split_vias false -orthogonal_only true -allow_jog { padcore_ring  block_ring } -skip_via_on_pin {  standardcell } -skip_via_on_wire_shape {  noshape   }
addStripe -nets {CVDD CVSS} -layer M10 -direction vertical -width 4 -spacing 2 -set_to_set_distance 16 -start_from left -start_offset 4 -stop_offset 4 -switch_layer_over_obs false -max_same_layer_jog_length 2 -padcore_ring_top_layer_limit AP -padcore_ring_bottom_layer_limit M1 -block_ring_top_layer_limit AP -block_ring_bottom_layer_limit M1 -use_wire_group 0 -snap_wire_center_to_grid None

#selectInst input_SRAM0/Input_SRAM_0
#selectInst Weight_SRAM_model3/Weight_SRAM_0
#selectInst Weight_SRAM_model2/Weight_SRAM_0
#selectInst Weight_SRAM_model1/Weight_SRAM_0
#selectInst Weight_SRAM_model0/Weight_SRAM_0
#selectInst Weight_SRAM_model4/Weight_SRAM_0
#selectInst Weight_SRAM_model5/Weight_SRAM_0
#selectInst Weight_SRAM_model6/Weight_SRAM_0
#selectInst Weight_SRAM_model7/Weight_SRAM_0
#selectInst input_SRAM1/Input_SRAM_0
#selectInst EDA_SRAM1/EDA_SRAM_0
#selectInst EDA_SRAM0/EDA_SRAM_0

#setAddStripeMode -ignore_block_check false -break_at {  selected_block  } -route_over_rows_only false -rows_without_stripes_only false -extend_to_closest_target none -stop_at_last_wire_for_area false -partial_set_thru_domain false -ignore_nondefault_domains false -trim_antenna_back_to_shape none -#spacing_type edge_to_edge -spacing_from_block 0 -stripe_min_length stripe_width -stacked_via_top_layer M10 -stacked_via_bottom_layer M1 -via_using_exact_crossover_size false -split_vias false -orthogonal_only true -allow_jog { padcore_ring  block_ring } -skip_via_on_pin {  standardcell } -skip_via_on_wire_shape {  noshape   }
#addStripe -nets {CVDD CVSS} -layer M9 -direction horizontal -width 4 -spacing 4 -set_to_set_distance 12 -start_from bottom -start_offset 2 -stop_offset 2 -switch_layer_over_obs false -max_same_layer_jog_length 2 -padcore_ring_top_layer_limit AP -padcore_ring_bottom_layer_limit M1 -block_ring_top_layer_limit AP -block_ring_bottom_layer_limit M1 -use_wire_group 0 -snap_wire_center_to_grid None


sroute -connect { corePin } -layerChangeRange { M1(1) M10(10) } -blockPinTarget { nearestTarget } -padPinPortConnect { allPort oneGeom } -padPinTarget { nearestTarget } -corePinTarget { firstAfterRowEnd } -floatingStripeTarget { blockring padring ring stripe ringpin blockpin followpin } -allowJogging 1 -crossoverViaLayerRange { M1(1) M10(10) } -nets { CVDD CVSS } -allowLayerChange 1 -blockPin all -targetViaLayerRange { M1(1) M10(10) }

#save
saveDesign save/step2_powerplan.enc

set DSEE_REG [dbget top.insts.name Digit_Sparsity_Exploiting_Engine0/*]
set DAA_REG [dbget top.insts.name DAA*/*]
group_path -name DSEE2DAA -from $DSEE_REG -to $DAA_REG
setPathGroupOptions DSEE2DAA -effortLevel high -targetSlack 0.05

