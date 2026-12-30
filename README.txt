==============================================================================
 EE224 Digital Systems - Project Assignment
 Design of an 8-bit CISC-Based Hexadecimal Calculator
 Ayush Pati, Roll No. 25B3901                                   November 2026
==============================================================================

The calculator is built around the AP-8, an 8-bit microprocessor written in
Verilog for this project (8-bit data bus, 16-bit address bus, 35 instructions).
The processor runs a program from an external Flash ROM, uses an external
static RAM, reads a 4 x 5 key matrix and drives a multiplexed 4-digit
common-cathode seven-segment display.  Interrupt sources: keypad, CLEAR button.

Using it:  type a number (hex digits, 00..FF), press  +  -  or  x , type the
second number, press  = .  Results: up to four hex digits; a negative
difference is shown with a minus sign.


1. WHAT IS IN THIS FOLDER
------------------------------------------------------------------------------
  Report/
     EE224_Project_Report.pdf    the final technical report
     EE224_Project_Report.html   the same report as a web page
     AP8_Instruction_Set.pdf     instruction-set specification (Section 1 of the report)
     AP8_Code_Listings.pdf       every source file with line numbers, for printing
     figures/                    all figures of the report as pictures

  rtl/            the design: 12 Verilog files
     regs.v            registers (regn, reg16)
     alu8.v            full adder, ripple-carry adder, 8-bit ALU
     mul8.v            shift-and-add multiplier
     ap8_datapath.v    data-path of the processor
     ap8_control.v     control unit of the processor
     ap8_cpu.v         the AP-8 processor (top level of the microprocessor)
     glue.v            3-to-8 decoder, clock divider, reset synchroniser, tick generator
     keypad_if.v       keypad interface
     button_irq.v      CLEAR-button interface
     seg7_hex.v        hexadecimal to seven-segment decoder
     display_if.v      display interface
     calc_system.v     the complete calculator (system level)

  models/         sram6116.v : simulation model of the 2K x 8 static RAM
  fw/             programs for the AP-8
     calc.asm          the calculator program          (source)
     test_arith.asm    test program: arithmetic
     test_mem.asm      test program: memory access
     test_int.asm      test program: reset and interrupts
     *.lst             assembler listings (address, machine code, source)
     *.hex             the program bytes as text (address, byte)
     *_rom.v           Flash-ROM simulation model holding the program
  tools/          apasm.py : the assembler that produces .lst, .hex and _rom.v
  tb/             9 testbenches and cpu_testbed.v (processor + memories + test ports)
  sim/logs/       text output of every testbench
  sim/waveforms/  simulation waveforms, one .vcd file per testbench
     png/              the timing diagrams of the report as pictures
  extra_verification/   additional checks (Section 7.8 of the report), see part 5
  run_all.sh      assembles the programs, then compiles and runs all testbenches


2. THE DELIVERABLES ASKED FOR IN THE ASSIGNMENT
------------------------------------------------------------------------------
  Verilog source files            rtl/   models/   fw/*_rom.v
  Instruction-set specification   Report/AP8_Instruction_Set.pdf
  Circuit diagrams                report Sections 2, 3, 5 and 6;  Report/figures/
  Testbenches                     tb/
  Simulation waveforms            sim/waveforms/*.vcd,  sim/waveforms/png/,
                                  report Sections 4, 6 and 7
  Final technical report          Report/EE224_Project_Report.pdf


3. RUNNING THE SIMULATIONS (Icarus Verilog)
------------------------------------------------------------------------------
  Needs:  Icarus Verilog (iverilog, vvp) and Python 3.   GTKWave shows the waveforms.

      bash run_all.sh                 all nine testbenches (about one minute)
      bash run_all.sh tb_alu          one testbench
      gtkwave sim/waveforms/tb_cpu_arith.vcd

  Every testbench checks its own results and ends with one line:

      RESULT: tb_alu PASSED               1 049 104 cases   ALU, all operand pairs
      RESULT: tb_mul8 PASSED                 65 540 cases   multiplier, all operand pairs
      RESULT: tb_cpu_arith PASSED                63 checks  arithmetic on the processor
      RESULT: tb_cpu_memory PASSED               43 checks  memory access, bus timing
      RESULT: tb_cpu_reset_int PASSED            51 checks  reset and interrupts
      RESULT: tb_keypad PASSED                  128 checks  keypad input
      RESULT: tb_display PASSED                  32 checks  display output (+ 131 072 values)
      RESULT: tb_system PASSED                  185 checks  the complete calculator
      RESULT: tb_system_realtime PASSED           5 checks  the same with the real time base

  To run one testbench by hand, for example the complete calculator:

      python3 tools/apasm.py fw/calc.asm -o fw --rom fw/calc_rom.v
      iverilog -g2005 -o calc.vvp tb/tb_system.v rtl/*.v models/sram6116.v fw/calc_rom.v
      vvp calc.vvp


4. WITH ANOTHER SIMULATOR (Vivado, Quartus / ModelSim)
------------------------------------------------------------------------------
  The code is plain Verilog-2001 and needs no include files and no memory
  files (the ROM contents are inside the _rom.v models).  Add these files to
  a simulation project and choose the testbench as the top module:

      tb_alu               tb/tb_alu.v  rtl/alu8.v
      tb_mul8              tb/tb_mul8.v  rtl/mul8.v
      tb_keypad            tb/tb_keypad.v  rtl/keypad_if.v  rtl/button_irq.v  rtl/glue.v
      tb_display           tb/tb_display.v  rtl/display_if.v  rtl/seg7_hex.v  rtl/regs.v
      tb_cpu_arith         tb/tb_cpu_arith.v  tb/cpu_testbed.v  models/sram6116.v
                           fw/test_arith_rom.v  + the processor files (*)
      tb_cpu_memory        the same with tb/tb_cpu_memory.v and fw/test_mem_rom.v
      tb_cpu_reset_int     the same with tb/tb_cpu_reset_int.v and fw/test_int_rom.v
      tb_system            tb/tb_system.v  all 12 files of rtl/  models/sram6116.v  fw/calc_rom.v
      tb_system_realtime   the same with tb/tb_system_realtime.v

      (*) processor files: rtl/regs.v  alu8.v  mul8.v  ap8_datapath.v  ap8_control.v
                           ap8_cpu.v  glue.v

  Every _rom.v file defines the same module, flash_rom, with a different
  program inside, so a simulation must contain exactly ONE of them.
  Let the simulation run until the testbench calls $finish (in Vivado: run -all).
  The longest testbenches simulate less than one second of circuit time.


5. EXTRA VERIFICATION (folder extra_verification)
------------------------------------------------------------------------------
      ap8_iss.py                 reference model of the instruction set (Python)
      gen_random.py              random test programs
      run_cosim.py, tb_cosim.v   run a program on the Verilog processor and on the
                                 reference model and compare every bus cycle
      exhaustive_fw.py           all 196 608 calculations of the calculator program
      run_extra.sh               runs both checks (about 5 minutes)
      run_second_simulator.sh    runs the nine testbenches with Verilator
      cosim_400_programs.log     400 random programs: 0 differences
      all_calculations.log       196 608 calculations: 0 wrong
      second_simulator.log       all nine testbenches pass on the second simulator too


6. MODULE HIERARCHY
------------------------------------------------------------------------------
  calc_system                         the calculator (system-level schematic, Fig. 3.2)
    clkdiv2, reset_sync, tickgen      clock source, reset, 1.024 ms tick     (glue.v)
    U1  ap8_cpu                       the AP-8 microprocessor
          ap8_control                 instruction decoder, sequencer, interrupt logic
          ap8_datapath                registers, internal bus, address multiplexer
            regn (x7), reg16 (x3)     A B C TMP IR W Z;  PC SP HL
            alu8 -> addern -> fulladd
            mul8
    U2  flash_rom                     program memory (simulation model)
    U3  sram6116                      data memory    (simulation model)
    U4, U5  dec138                    memory decoder, I/O port decoder
    U6  keypad_if                     keypad scanner, interrupt INT1
    U7  button_irq                    CLEAR button, interrupt INT0
    U8  display_if -> seg7_hex        display logic
