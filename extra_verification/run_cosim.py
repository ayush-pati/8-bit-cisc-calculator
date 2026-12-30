#!/usr/bin/env python3
"""
run_cosim.py - compare the Verilog AP-8 with the Python reference model

For every seed a random program is generated (gen_random.py) and run twice:
    1. on the Verilog processor (Icarus Verilog, harness tb_cosim.v)
    2. on the reference model   (ap8_iss.py)
The two runs must agree on
    - every bus cycle: kind (memory read/write, I/O read/write), address, data
    - the final values of A, B, C, HL, SP, PC, the flags and IE
    - the total number of T-states

Use:    python3 extra_verification/run_cosim.py 1 401        (seeds 1..400)
Needs:  iverilog and vvp on the PATH
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, HERE)
import apasm
import ap8_iss
import gen_random

WORK = os.path.join(ROOT, 'sim', 'build', 'cosim')          # scratch files
RTL = [os.path.join(ROOT, 'rtl', f) for f in
       ('regs.v', 'alu8.v', 'mul8.v', 'ap8_datapath.v', 'ap8_control.v', 'ap8_cpu.v', 'glue.v')]
BED = [os.path.join(HERE, 'tb_cosim.v'), os.path.join(ROOT, 'tb', 'cpu_testbed.v'),
       os.path.join(ROOT, 'models', 'sram6116.v')]
IN_PORTS = [0x3C, 0xA5, 0x0F, 0xF0]                          # values on input ports 0..3 (same in tb_cosim.v)


def run(seed):
    """Run one random program on both models.  Returns (ok, instructions, bus cycles, T-states)."""
    # --- the program: assemble it and write the ROM model for the Verilog run
    src = gen_random.gen(seed)
    asm = os.path.join(WORK, f'p{seed}.asm')
    open(asm, 'w').write(src)
    image, listing, symbols = apasm.assemble(src.splitlines(True))
    rom = os.path.join(WORK, f'p{seed}_rom.v')
    apasm.write_rom(rom, image, listing, 'flash_rom', asm)

    # --- reference model: expected output lines
    cpu = ap8_iss.AP8(image, io_in=lambda port: IN_PORTS[port & 3])
    n_instr = cpu.run()
    exp = [f'BUS {kind} {addr:04x} {data:02x}' for (kind, addr, data) in cpu.trace]
    exp.append(f'END A={cpu.A:02x} B={cpu.B:02x} C={cpu.C:02x} HL={cpu.HL:04x} SP={cpu.SP:04x} '
               f'PC={cpu.PC:04x} S={cpu.S} Z={cpu.Z} CY={cpu.CY} IE={cpu.IE}')
    exp.append(f'TSTATES {cpu.tstates}')

    # --- Verilog processor
    vvp = os.path.join(WORK, f'p{seed}.vvp')
    subprocess.run(['iverilog', '-g2005', '-o', vvp] + BED + [rom] + RTL, check=True)
    got = subprocess.run(['vvp', vvp], capture_output=True, text=True).stdout.splitlines()
    got = [g for g in got if g.startswith(('BUS', 'END', 'TSTATES', 'TIMEOUT'))]
    os.remove(vvp)

    # --- compare
    ok = got == exp
    if not ok:
        for i, (g, e) in enumerate(zip(got, exp)):
            if g != e:
                print(f'seed {seed}: first difference at line {i}: Verilog "{g}"   model "{e}"')
                break
        else:
            print(f'seed {seed}: number of lines differs: Verilog {len(got)}, model {len(exp)}')
    return ok, n_instr, len(cpu.trace), cpu.tstates


if __name__ == '__main__':
    lo, hi = int(sys.argv[1]), int(sys.argv[2])
    os.makedirs(WORK, exist_ok=True)
    bad = n_i = n_b = n_t = 0
    for seed in range(lo, hi):
        ok, i, b, t = run(seed)
        n_i += i
        n_b += b
        n_t += t
        if not ok:
            bad += 1
    print(f'cosim seeds {lo}..{hi - 1}: {hi - lo - bad} passed, {bad} failed; '
          f'{n_i} instructions, {n_b} bus cycles, {n_t} T-states compared')
    sys.exit(1 if bad else 0)
