#!/usr/bin/env python3
"""
gen_random.py - random AP-8 test programs for the co-simulation (run_cosim.py)

A program is a list of about 120 random "blocks" followed by HLT and four small
subroutines.  The rules below make every program end, whatever the data:
    - jumps (all seven conditions) only go FORWARD to a later block
    - PUSH is always followed by a POP in the same block (the stack stays balanced)
    - CALL only calls the four subroutines, which contain no CALL themselves
    - memory operands stay inside 8000h..801Fh, which the program fills first
Every instruction of the AP-8 is used, in every addressing mode, including
undefined opcodes (which must behave as NOP) and the interrupt-entry opcodes
0Eh / 0Fh written as data bytes.

Use:    python3 extra_verification/gen_random.py 7          (prints the program for seed 7)
"""
import random
import sys

REGS = ['A', 'B', 'C']
ALU = ['ADD', 'ADC', 'SUB', 'SBB', 'AND', 'OR', 'XOR', 'CMP']
JCC = ['JMP', 'JZ', 'JNZ', 'JC', 'JNC', 'JM', 'JP']
# some opcodes that are not in the instruction table (they must behave as NOP)
UNDEF = [0x05, 0x06, 0x0A, 0x0D, 0x1F, 0x21, 0x22, 0x27, 0x32, 0x3B, 0x45, 0x4F, 0x52, 0x57,
         0x68, 0x6F, 0x75, 0x7F, 0x86, 0x8F, 0x9A, 0xA6, 0xBB, 0xC7, 0xDE, 0xE6, 0xFF]

def gen(seed, nblocks=120):
    """Return the assembly source text of the random program for this seed."""
    r = random.Random(seed)
    inx_left = [30]                 # at most 30 INX H, so that HL stays inside the initialised RAM
    def h8(): return f'#0{r.randrange(256):02X}h'
    def addr(): return f'0{0x8000 + r.randrange(0x20):04X}h'
    def reg(): return r.choice(REGS)
    def regm(): return r.choice(REGS + ['M'])
    def simple(allow_call=True):
        """One random block: a list of one or more instructions."""
        k = r.randrange(100)
        if k < 22:
            op = r.choice(ALU); m = r.randrange(4)
            if m == 0: return [f'{op} {reg()}']
            if m == 1: return [f'{op} M']
            if m == 2: return [f'{op} {h8()}']
            return [f'{op} {addr()}']
        if k < 32:
            d, s = regm(), regm()
            if d == 'M' and s == 'M': s = 'A'
            return [f'MOV {d},{s}']
        if k < 40: return [f'MVI {regm()},{h8()}']
        if k < 50: return [f'{r.choice(["INR","DCR"])} {regm()}']
        if k < 55: return [f'LDA {addr()}']
        if k < 60: return [f'STA {addr()}']
        if k < 64: return [f'LXI H,#0{0x8000 + r.randrange(0x20):04X}h']
        if k < 68:
            if inx_left[0] > 0:
                inx_left[0] -= 1
                return ['INX H']
            return ['NOP']
        if k < 76: return ['MUL']
        if k < 80: return [f'IN 0{r.randrange(4):02X}h']
        if k < 84: return [f'OUT 0{r.randrange(4):02X}h']
        if k < 86: return [r.choice(['EI', 'DI'])]
        if k < 88: return ['NOP']
        if k < 91: return [f'DB 0{r.choice(UNDEF):02X}h']
        if k < 93: return [f'DB 0{r.choice([0x0E, 0x0F]):02X}h']        # software trap
        if k < 97 and allow_call: return [f'CALL SUB{r.randrange(4)}']
        # push ... pop pair
        a, b = r.choice(REGS + ['F']), r.choice(REGS + ['F'])
        body = []
        for _ in range(r.randrange(3)):
            body += simple(False)
        return [f'PUSH {a}'] + body + [f'POP {b}']
    lines = ['        ORG 0000h', '        JMP MAIN',
             '        ORG 0008h', '        INR C', '        XOR B', '        RETI',
             '        ORG 0010h', '        DCR B', '        ADD C', '        RETI',
             '        ORG 0020h',
             'MAIN:   LXI SP,#8800h', '        LXI H,#8000h', '        MVI B,#40h', f'        MVI A,{h8()}',
             'INIT:   MOV M,A', f'        ADD {h8()}', '        INX H', '        DCR B', '        JNZ INIT',
             f'        LXI H,#0{0x8000 + r.randrange(0x20):04X}h',
             f'        MVI A,{h8()}', f'        MVI B,{h8()}', f'        MVI C,{h8()}']
    blocks = [simple() for _ in range(nblocks)]
    # insert forward jumps between blocks
    out = []
    for i, b in enumerate(blocks):
        out.append((f'L{i}:', b))
    body = []
    for i, (lab, b) in enumerate(out):
        first = True
        for ins in b:
            body.append(f'{lab if first else "":8s}{ins}')
            first = False
        if r.randrange(100) < 18 and i + 2 < nblocks:
            tgt = r.randrange(i + 1, min(nblocks, i + 6))
            body.append(f'        {r.choice(JCC)} L{tgt}')
    lines += body
    lines.append('        HLT')
    for s in range(4):
        sub = []
        for _ in range(r.randrange(1, 5)):
            sub += simple(False)
        lines.append(f'SUB{s}:   ' + sub[0])
        lines += ['        ' + x for x in sub[1:]]
        lines.append('        RET')
    return '\n'.join(lines) + '\n'

if __name__ == '__main__':
    sys.stdout.write(gen(int(sys.argv[1])))
