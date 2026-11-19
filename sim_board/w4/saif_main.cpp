// Match the testbench RUN-to-HALT window. The timescale precision is 1 ps.
#include "Vtb_npu_w4.h"
#include "verilated_saif_c.h"

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    context.traceEverOn(true);
    Vtb_npu_w4 model(&context);
    VerilatedSaifC trace;
    model.trace(&trace, 99);
    constexpr uint64_t start_ps = 20000;  // Four 5 ns reset clocks
    while (!context.gotFinish()) {
        model.eval();
        if (context.time() == start_ps) trace.open("activity.saif");
        if (context.time() >= start_ps) trace.dump(context.time() - start_ps);
        if (context.gotFinish()) break;
        if (!model.eventsPending()) return 2;
        context.time(model.nextTimeSlot());
    }
    model.final();
    trace.close();
    return 0;
}
