#!/bin/bash
#=============================================================================
# run_second_simulator.sh  -  run the nine testbenches on a SECOND simulator
#
# run_all.sh uses Icarus Verilog.  This script compiles and runs the same
# testbenches, unchanged, with Verilator (version 5 or newer, which supports
# testbenches with delays).  The two simulators are written independently and
# order the events inside a time step differently, so equal results show that
# the design and the testbenches do not depend on one simulator.
#
# Needs:  verilator 5.x and a C++ compiler; the programs must already be
#         assembled (run_all.sh does that)
# Use:    ./extra_verification/run_second_simulator.sh
# Result: extra_verification/second_simulator.log
#=============================================================================
cd "$(dirname "$0")/.." || exit 1
WORK=sim/build/verilator
mkdir -p $WORK
LOG=extra_verification/second_simulator.log

CPU="rtl/regs.v rtl/alu8.v rtl/mul8.v rtl/ap8_datapath.v rtl/ap8_control.v rtl/ap8_cpu.v"
BED="$CPU rtl/glue.v models/sram6116.v tb/cpu_testbed.v"
SYS="$CPU rtl/glue.v rtl/keypad_if.v rtl/button_irq.v rtl/seg7_hex.v rtl/display_if.v \
     rtl/calc_system.v models/sram6116.v fw/calc_rom.v"

sources() {
    case $1 in
        tb_alu)             echo "rtl/alu8.v" ;;
        tb_mul8)            echo "rtl/mul8.v" ;;
        tb_cpu_arith)       echo "$BED fw/test_arith_rom.v" ;;
        tb_cpu_memory)      echo "$BED fw/test_mem_rom.v" ;;
        tb_cpu_reset_int)   echo "$BED fw/test_int_rom.v" ;;
        tb_keypad)          echo "rtl/keypad_if.v rtl/button_irq.v rtl/glue.v" ;;
        tb_display)         echo "rtl/display_if.v rtl/seg7_hex.v rtl/regs.v" ;;
        tb_system)          echo "$SYS" ;;
        tb_system_realtime) echo "$SYS" ;;
    esac
}

echo "Second simulator: $(verilator --version)" > $LOG
pass=0; fail=0
for tb in tb_alu tb_mul8 tb_cpu_arith tb_cpu_memory tb_cpu_reset_int tb_keypad tb_display tb_system tb_system_realtime; do
    echo "=== $tb"
    # warnings are switched off here: they are style remarks, not errors
    verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
              --top-module $tb -Mdir $WORK/$tb -o sim tb/$tb.v $(sources $tb) > $WORK/$tb.build.log 2>&1 \
        || { echo "$tb: did not compile" | tee -a $LOG; fail=$((fail+1)); continue; }
    ( cd $WORK && ./$tb/sim ) > $WORK/$tb.log 2>&1
    grep -a "checks,\|test cases,\|multiplications,\|RESULT" $WORK/$tb.log | tee -a $LOG
    if grep -aq "RESULT: $tb PASSED" $WORK/$tb.log; then pass=$((pass+1)); else fail=$((fail+1)); fi
done
echo "-----------------------------------------------"            | tee -a $LOG
echo "second simulator: testbenches passed: $pass   failed: $fail" | tee -a $LOG
[ $fail -eq 0 ]
