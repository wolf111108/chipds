database -open -shm -into test.shm waves -default -event
probe -create -database waves tb -all -depth all
probe -create -database waves uvm_pkg::uvm_top -all -depth all
#uvm_phase -stop_at -end connect
run
#uvm_set "*" "recording_detail" UVM_FULL
