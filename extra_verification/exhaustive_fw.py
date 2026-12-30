#!/usr/bin/env python3
"""
exhaustive_fw.py - run the calculator firmware (calc.asm) on the reference
model for EVERY calculation:  256 x 256 operand pairs x 3 operators = 196 608.
Keys are delivered as interrupts, exactly as the keypad interface does, and
the text on the display is worked out from the three display ports.

Use:    python3 extra_verification/exhaustive_fw.py         (takes about a minute)
"""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, HERE)
import apasm
import ap8_iss

image, _, _ = apasm.assemble(open(os.path.join(ROOT, 'fw', 'calc.asm')).readlines())

def shown(ports):
    """Text on the 4-digit display for the port values LO, HI, CTL (same rules as display_if.v)."""
    lo, hi, ctl = ports[0], ports[1], ports[2]
    if not ctl & 2:
        return '    '
    v = (hi << 8) | lo
    neg = bool(ctl & 1) and bool(v & 0x8000)
    mag = (-v) & 0xFFFF if neg else v
    digits = f'{mag:X}'.replace('B', 'b').replace('D', 'd')
    return ('-' + digits.rjust(3)) if neg else digits.rjust(4)

def hexs(n):
    """Hexadecimal text as the display shows it (b and d in lower case)."""
    return f'{n:X}'.replace('B', 'b').replace('D', 'd')

key = [0]                                   # code of the key being pressed (read by IN 00h)
cpu = ap8_iss.AP8(image, io_in=lambda port: key[0])
ports = [0, 0, 0, 0]                        # last values written to the output ports
min_sp = [0xFFFF]                           # lowest stack pointer seen
max_t = [0]                                 # longest key service routine, in T-states

def settle():
    """Run from reset until the main program halts (HLT)."""
    n = len(cpu.out)
    cpu.run()
    for p, v in cpu.out[n:]:
        ports[p & 3] = v
    del cpu.out[:]
    del cpu.trace[:]

def press(code):
    """One key press: interrupt level 1, then run the service routine until the next HLT."""
    key[0] = code
    t0 = cpu.tstates
    assert cpu.halted and cpu.interrupt(1), 'interrupt not accepted'
    while not cpu.halted:
        cpu.step()
        if cpu.SP < min_sp[0]:
            min_sp[0] = cpu.SP
    for p, v in cpu.out:
        ports[p & 3] = v
    del cpu.out[:]
    del cpu.trace[:]
    max_t[0] = max(max_t[0], cpu.tstates - t0)

settle()
assert shown(ports) == '   0', shown(ports)
t = time.time()
bad = 0
n = 0
for a in range(256):
    for b in range(256):
        for op, code in (('+', 0x10), ('-', 0x11), ('x', 0x12)):
            press(a >> 4); press(a & 15); press(code); press(b >> 4); press(b & 15); press(0x13)
            if op == '+':
                want = hexs(a + b).rjust(4)
            elif op == 'x':
                want = hexs(a * b).rjust(4)
            elif a >= b:
                want = hexs(a - b).rjust(4)
            else:
                want = '-' + hexs(b - a).rjust(3)
            got = shown(ports)
            n += 1
            if got != want:
                bad += 1
                if bad <= 10:
                    print(f'WRONG {a:02X} {op} {b:02X} = "{got}" expected "{want}"')
print(f'exhaustive firmware check: {n} calculations, {bad} wrong; '
      f'lowest stack pointer {min_sp[0]:04X}h, longest key service {max_t[0]} T-states; '
      f'{time.time() - t:.0f} s')
