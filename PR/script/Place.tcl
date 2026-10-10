#Open innovus
# module load cadence/innovus/1614_000
# innovus -cpus 16
# place
place_opt_design

optDesign -preCTS -setup

#save
saveDesign save/step3_place.enc

checkPlace
#deleteHaloFromBlock -allBlock



