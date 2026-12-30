#!/usr/bin/env python3
"""
apasm.py - two-pass assembler for the AP-8 microprocessor (EE224 project)

Usage:
    python3 apasm.py program.asm [-o OUTDIR] [--rom FILE.v] [--module NAME]

Outputs (in OUTDIR, default = folder of the source file):
    program.lst   listing: address, machine code, source line
    program.hex   one byte per line "AAAA DD" (only the bytes that are used)
    FILE.v        Verilog model of the Flash ROM holding the program
                  (a case statement: address -> byte), if --rom is given

Source format (one statement per line, ';' starts a comment):
    [label:]  MNEMONIC  operands
    NAME      EQU   expression          ; constant
              ORG   expression          ; set the location counter
              DB    expr, expr, ...     ; data bytes

Numbers : 25 (decimal), 1Fh or 0x1F (hexadecimal), 1010b (binary)
Operands: register names A B C M (M = memory byte addressed by HL), F (flags),
          '#expr' = immediate value, 'expr' alone = memory address (direct).
Expressions may use + and - and the symbol $ (address of this statement).
"""
import argparse
import os
import re
import sys

REG = {'A': 0, 'B': 1, 'C': 2, 'M': 3}          # 2-bit register codes
STK = {'A': 0, 'B': 1, 'C': 2, 'F': 3}          # PUSH / POP operands
ALU = {'ADD': 0, 'ADC': 1, 'SUB': 2, 'SBB': 3, 'AND': 4, 'OR': 5, 'XOR': 6, 'CMP': 7}
JCC = {'JMP': 0, 'JZ': 1, 'JNZ': 2, 'JC': 3, 'JNC': 4, 'JM': 5, 'JP': 6}
IMPLIED = {'NOP': 0x00, 'HLT': 0x01, 'EI': 0x02, 'DI': 0x03, 'MUL': 0x04,
           'RET': 0x71, 'RETI': 0x72}
RESERVED = set(REG) | set(STK) | {'H', 'SP', 'HL'}


class AsmError(Exception):
    pass


def parse_number(tok):
    t = tok.strip()
    if re.fullmatch(r'0[xX][0-9A-Fa-f]+', t):
        return int(t[2:], 16)
    if re.fullmatch(r'[0-9][0-9A-Fa-f]*[hH]', t):
        return int(t[:-1], 16)
    if re.fullmatch(r'[01]+[bB]', t):
        return int(t[:-1], 2)
    if re.fullmatch(r'[0-9]+', t):
        return int(t, 10)
    return None


def evaluate(expr, symbols, loc, final):
    """Evaluate 'term (+|- term)*'.  In pass 1 (final=False) unknown symbols give 0."""
    expr = expr.strip()
    if not expr:
        raise AsmError('missing expression')
    parts = re.split(r'([+-])', expr)
    total, sign = 0, 1
    for p in parts:
        p = p.strip()
        if p == '+':
            sign = 1
            continue
        if p == '-':
            sign = -1
            continue
        if p == '':
            continue
        if p == '$':
            v = loc
        else:
            v = parse_number(p)
            if v is None:
                key = p.upper()
                if key in symbols:
                    v = symbols[key]
                elif final:
                    raise AsmError(f'undefined symbol "{p}"')
                else:
                    v = 0
        total += sign * v
        sign = 1
    return total


def split_operands(text):
    return [t.strip() for t in text.split(',')] if text.strip() else []


def encode(mn, ops, symbols, loc, final):
    """Return the list of bytes for one instruction."""
    def val(e):
        return evaluate(e, symbols, loc, final)

    def byte(e):
        v = val(e)
        if final and not (-128 <= v <= 255):
            raise AsmError(f'value {v} does not fit in 8 bits')
        return v & 0xFF

    def word(e):
        v = val(e)
        if final and not (0 <= v <= 0xFFFF):
            raise AsmError(f'value {v} does not fit in 16 bits')
        return [v & 0xFF, (v >> 8) & 0xFF]            # low byte first

    def imm(e):
        if not e.startswith('#'):
            raise AsmError('immediate operand must start with #')
        return e[1:]

    def need(n):
        if len(ops) != n:
            raise AsmError(f'{mn} needs {n} operand(s)')

    U = [o.upper() for o in ops]

    if mn in IMPLIED:
        need(0)
        return [IMPLIED[mn]]
    if mn == 'MOV':
        need(2)
        if U[0] not in REG or U[1] not in REG:
            raise AsmError('MOV operands must be A, B, C or M')
        if U[0] == 'M' and U[1] == 'M':
            raise AsmError('MOV M,M is not an instruction')
        return [0x10 | (REG[U[0]] << 2) | REG[U[1]]]
    if mn == 'MVI':
        need(2)
        if U[0] not in REG:
            raise AsmError('MVI destination must be A, B, C or M')
        return [0x20 | (REG[U[0]] << 2), byte(imm(ops[1]))]
    if mn in ('INR', 'DCR'):
        need(1)
        if U[0] not in REG:
            raise AsmError(f'{mn} operand must be A, B, C or M')
        return [0x30 | (REG[U[0]] << 2) | (1 if mn == 'DCR' else 0)]
    if mn == 'LDA':
        need(1)
        return [0x40] + word(ops[0])
    if mn == 'STA':
        need(1)
        return [0x41] + word(ops[0])
    if mn == 'LXI':
        need(2)
        if U[0] == 'H':
            return [0x42] + word(imm(ops[1]))
        if U[0] == 'SP':
            return [0x43] + word(imm(ops[1]))
        raise AsmError('LXI destination must be H or SP')
    if mn == 'INX':
        need(1)
        if U[0] != 'H':
            raise AsmError('INX operand must be H')
        return [0x44]
    if mn in ('PUSH', 'POP'):
        need(1)
        if U[0] not in STK:
            raise AsmError(f'{mn} operand must be A, B, C or F')
        return [0x50 | (STK[U[0]] << 2) | (1 if mn == 'POP' else 0)]
    if mn in JCC:
        need(1)
        return [0x60 | JCC[mn]] + word(ops[0])
    if mn == 'CALL':
        need(1)
        return [0x70] + word(ops[0])
    if mn == 'IN':
        need(1)
        return [0x73, byte(ops[0])]
    if mn == 'OUT':
        need(1)
        return [0x74, byte(ops[0])]
    if mn in ALU:
        need(1)
        base = 0x80 | (ALU[mn] << 4)
        if U[0] in REG:
            return [base | REG[U[0]]]                 # register / register-indirect
        if ops[0].startswith('#'):
            return [base | 4, byte(ops[0][1:])]       # immediate
        return [base | 5] + word(ops[0])              # direct
    raise AsmError(f'unknown mnemonic "{mn}"')


def assemble(lines):
    symbols = {}
    result = None
    for final in (False, True):
        loc = 0
        image = {}
        listing = []
        for num, raw in enumerate(lines, 1):
            text = raw.rstrip('\n')
            code = text.split(';', 1)[0].strip()
            entry = {'num': num, 'text': text, 'addr': None, 'bytes': []}
            try:
                if code:
                    label = None
                    m = re.match(r'^([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.*)$', code)
                    if m:
                        label, code = m.group(1), m.group(2).strip()
                    m = re.match(r'^([A-Za-z_][A-Za-z0-9_]*)\s+EQU\s+(.+)$', code, re.I)
                    if m:
                        name = m.group(1).upper()
                        if name in RESERVED:
                            raise AsmError(f'"{name}" is a register name')
                        symbols[name] = evaluate(m.group(2), symbols, loc, final)
                        entry['equ'] = symbols[name]
                        code = ''
                    if label:
                        name = label.upper()
                        if name in RESERVED:
                            raise AsmError(f'"{name}" is a register name')
                        if not final and name in symbols:
                            raise AsmError(f'label "{label}" defined twice')
                        symbols[name] = loc
                        entry['addr'] = loc
                    if code:
                        parts = code.split(None, 1)
                        mn = parts[0].upper()
                        rest = parts[1] if len(parts) > 1 else ''
                        if mn == 'ORG':
                            loc = evaluate(rest, symbols, loc, True)
                            entry['addr'] = loc
                        elif mn == 'DB':
                            data = [evaluate(e, symbols, loc, final) & 0xFF
                                    for e in split_operands(rest)]
                            entry['addr'], entry['bytes'] = loc, data
                        else:
                            data = encode(mn, split_operands(rest), symbols, loc, final)
                            entry['addr'], entry['bytes'] = loc, data
                            entry['instr'] = code
                        for i, b in enumerate(entry['bytes']):
                            if final and (loc + i) in image:
                                raise AsmError(f'address {loc + i:04X}h used twice')
                            image[loc + i] = b
                        loc += len(entry['bytes'])
            except AsmError as e:
                raise AsmError(f'line {num}: {e}\n    {text}') from None
            listing.append(entry)
        result = (image, listing, dict(symbols))
    return result


def write_listing(path, listing, symbols, title):
    with open(path, 'w') as f:
        f.write(f'; {title}\n')
        f.write('; ADDR  CODE       LINE  SOURCE\n')
        for e in listing:
            addr = f'{e["addr"]:04X}' if e['addr'] is not None else '    '
            if 'equ' in e:
                addr = f'={e["equ"]:04X}'[-5:].rjust(4)
            code = ' '.join(f'{b:02X}' for b in e['bytes'][:3])
            f.write(f'  {addr:>5}  {code:<9} {e["num"]:5d}  {e["text"]}\n')
            extra = e['bytes'][3:]
            a = (e['addr'] or 0) + 3
            while extra:
                f.write(f'  {a:04X}   {" ".join(f"{b:02X}" for b in extra[:3])}\n')
                extra, a = extra[3:], a + 3
        f.write('\n; SYMBOL TABLE\n')
        for name in sorted(symbols, key=lambda k: (symbols[k], k)):
            f.write(f';   {name:<12} = {symbols[name]:04X}h\n')


def write_hex(path, image):
    with open(path, 'w') as f:
        for a in sorted(image):
            f.write(f'{a:04X} {image[a]:02X}\n')


def write_rom(path, image, listing, module, source):
    starts = {e['addr']: e.get('instr', 'DB') for e in listing if e['bytes']}
    used = sorted(image)
    if used and used[-1] > 0x7FFF:
        raise AsmError('program does not fit in the 32 KB Flash ROM (0000h-7FFFh)')
    with open(path, 'w') as f:
        f.write(f'''//============================================================================
// {os.path.basename(path)}  -  simulation model of the external Flash ROM
//                (AT29C256-70 type, 32K x 8) holding "{os.path.basename(source)}"
//
// THIS FILE IS GENERATED BY apasm.py - DO NOT EDIT BY HAND.
// {len(used)} bytes are programmed; every other location reads FFh, as in an
// erased Flash memory.
//
// A read-only memory is a combinational circuit: for each address it gives
// one fixed byte.  It is described here by a case statement (Chapter 4).
// The pins behave like the real chip:
//      D = stored byte   when CE_n = 0 and OE_n = 0
//      D = high-Z        otherwise
// Simulation delays (ns), from the AT29C256-70 data sheet:
//      TACC = 70   address -> data valid      TOE = 40   OE_n -> data valid / float
//============================================================================
`timescale 1ns/1ps

module {module} #(parameter TACC = 70, TOE = 40)
(
    input  wire [14:0] A,         // address inputs A14..A0
    input  wire        CE_n,      // chip enable,   active low
    input  wire        OE_n,      // output enable, active low
    output wire [7:0]  D          // data outputs I/O7..I/O0
);
    reg  [7:0] Q;                 // byte stored at address A
    wire [7:0] Qd;                // the same byte after the access time
    wire       En;                // output drivers enabled

    always @(A)
        case (A)
''')
        for a in used:
            note = f'   // {starts[a]}' if a in starts else ''
            f.write(f"            15'h{a:04X}: Q = 8'h{image[a]:02X};{note}\n")
        f.write(f'''            default:  Q = 8'hFF;
        endcase

    assign #(TACC) Qd = Q;
    assign #(TOE)  En = ~CE_n & ~OE_n;
    assign D = En ? Qd : 8'bz;

endmodule
''')


def main():
    ap = argparse.ArgumentParser(description='AP-8 assembler')
    ap.add_argument('source')
    ap.add_argument('-o', '--outdir')
    ap.add_argument('--rom', help='write a Verilog Flash-ROM model to this file')
    ap.add_argument('--module', default='flash_rom', help='module name of the ROM model')
    args = ap.parse_args()

    outdir = args.outdir or os.path.dirname(os.path.abspath(args.source))
    os.makedirs(outdir, exist_ok=True)
    base = os.path.splitext(os.path.basename(args.source))[0]
    with open(args.source) as f:
        lines = f.readlines()
    try:
        image, listing, symbols = assemble(lines)
        write_listing(os.path.join(outdir, base + '.lst'), listing, symbols,
                      f'{os.path.basename(args.source)} - AP-8 assembler listing')
        write_hex(os.path.join(outdir, base + '.hex'), image)
        if args.rom:
            write_rom(args.rom, image, listing, args.module, args.source)
    except AsmError as e:
        sys.exit(f'apasm: error: {e}')
    print(f'apasm: {os.path.basename(args.source)}: {len(image)} bytes, '
          f'last address {max(image):04X}h' if image else 'apasm: empty program')


if __name__ == '__main__':
    main()
