#!/bin/bash
#=============================================================================
# run_all.sh  -  assemble the programs, then compile and run every testbench
#
# Needs:  Icarus Verilog (iverilog, vvp)  and  Python 3
#         (GTKWave opens the .vcd files)
#
# Use:    bash run_all.sh            run everything
#         bash run_all.sh tb_alu     run one testbench
#
# Results: sim/logs/<testbench>.log        text output of each testbench
#          sim/waveforms/<testbench>.vcd   waveforms (open with GTKWave)
#=============================================================================
cd "$(dirname "$0")" || exit 1
mkdir -p sim/logs sim/waveforms sim/build

# ---- 1. assemble the programs: listing + Verilog model of the Flash ROM ----
for prog in calc test_arith test_mem test_int; do
    python3 tools/apasm.py fw/$prog.asm -o fw --rom fw/${prog}_rom.v || exit 1
done

# ---- 2. source file groups --------------------------------------------------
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

ALL="tb_alu tb_mul8 tb_cpu_arith tb_cpu_memory tb_cpu_reset_int tb_keypad tb_display tb_system tb_system_realtime"
LIST=${1:-$ALL}

# ---- 3. compile and run ------------------------------------------------------
pass=0; fail=0
for tb in $LIST; do
    src=$(sources $tb)
    if [ -z "$src" ]; then echo "unknown testbench: $tb"; exit 1; fi
    echo "=== $tb"
    iverilog -g2005 -Wall -o sim/build/$tb.vvp tb/$tb.v $src || { fail=$((fail+1)); continue; }
    ( cd sim/waveforms && vvp ../build/$tb.vvp ) > sim/logs/$tb.log
    grep "RESULT" sim/logs/$tb.log
    if grep -q "RESULT: $tb PASSED" sim/logs/$tb.log; then pass=$((pass+1)); else fail=$((fail+1)); fi
done

echo "-----------------------------------------------"
echo "testbenches passed: $pass   failed: $fail"
[ $fail -eq 0 ]
