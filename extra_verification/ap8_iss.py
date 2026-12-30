#!/usr/bin/env python3
"""
ap8_iss.py - instruction-set simulator (reference model) of the AP-8 processor

A plain-Python model of WHAT every instruction does, written independently of
the Verilog.  It is used to cross-check the Verilog processor: both run the
same program and must produce the same sequence of bus cycles, the same final
register values and the same number of T-states.

Every machine cycle is recorded in self.trace as a tuple
    (kind, address, data)      kind = 'R' memory read, 'W' memory write,
                                      'I' I/O read,    'O' I/O write
"""


class AP8:
    def __init__(self, image, io_in=None):
        self.mem = [0xFF] * 0x10000           # erased ROM / unknown RAM read FFh
        for a, b in image.items():
            self.mem[a] = b
        self.ram_valid = set()
        self.io_in = io_in or (lambda port: 0x00)
        self.A = self.B = self.C = 0
        self.HL = self.SP = self.PC = 0
        self.S = self.Z = self.CY = 0
        self.IE = 0
        self.halted = False
        self.tstates = 0
        self.trace = []
        self.out = []                          # (port, value) of every OUT

    # ---------------- bus cycles ----------------
    def rd(self, addr):
        addr &= 0xFFFF
        if addr >= 0x8000 and addr not in self.ram_valid:
            raise RuntimeError(f'read of uninitialised RAM at {addr:04X}')
        v = self.mem[addr]
        self.trace.append(('R', addr, v))
        return v

    def wr(self, addr, v):
        addr &= 0xFFFF
        self.trace.append(('W', addr, v & 0xFF))
        if 0x8000 <= addr <= 0x87FF:
            self.mem[addr] = v & 0xFF
            self.ram_valid.add(addr)

    def fetch(self):
        v = self.rd(self.PC)
        self.PC = (self.PC + 1) & 0xFFFF
        return v

    def fetch16(self):
        lo = self.fetch()
        hi = self.fetch()
        return lo | (hi << 8)

    # ---------------- helpers ----------------
    def getreg(self, code):
        return (self.A, self.B, self.C)[code]

    def setreg(self, code, v):
        v &= 0xFF
        if code == 0:
            self.A = v
        elif code == 1:
            self.B = v
        else:
            self.C = v

    def flags_byte(self):
        return (self.S << 7) | (self.Z << 6) | self.CY

    def alu(self, op, y):
        a = self.A
        if op in (0, 1):                               # ADD, ADC
            r = a + y + (self.CY if op == 1 else 0)
            cy = 1 if r > 0xFF else 0
        elif op in (2, 3, 7):                          # SUB, SBB, CMP
            r = a - y - (self.CY if op == 3 else 0)
            cy = 1 if r < 0 else 0
        elif op == 4:
            r, cy = a & y, 0
        elif op == 5:
            r, cy = a | y, 0
        else:
            r, cy = a ^ y, 0
        r &= 0xFF
        self.S, self.Z, self.CY = r >> 7, int(r == 0), cy
        if op != 7:
            self.A = r

    def incdec(self, v, dec):
        r = (v - 1 if dec else v + 1) & 0xFF
        self.S, self.Z = r >> 7, int(r == 0)
        return r

    def push(self, v):
        self.SP = (self.SP - 1) & 0xFFFF
        self.wr(self.SP, v)

    def pop(self):
        v = self.rd(self.SP)
        self.SP = (self.SP + 1) & 0xFFFF
        return v

    def cond(self, c):
        return [True, self.Z == 1, self.Z == 0, self.CY == 1, self.CY == 0,
                self.S == 1, self.S == 0, False][c]

    # ---------------- one instruction ----------------
    def step(self):
        op = self.fetch()
        grp, dd, ss, mode = op >> 4, (op >> 2) & 3, op & 3, op & 15
        t = 4
        if op & 0x80 and mode <= 5:                    # ALU group
            aop = (op >> 4) & 7
            if mode <= 2:
                y = self.getreg(mode)
            elif mode == 3:
                y = self.rd(self.HL); t = 7
            elif mode == 4:
                y = self.fetch(); t = 7
            else:
                y = self.rd(self.fetch16()); t = 13
            self.alu(aop, y)
        elif grp == 1:                                 # MOV
            if dd != 3 and ss != 3:
                self.setreg(dd, self.getreg(ss))
            elif dd != 3:
                self.setreg(dd, self.rd(self.HL)); t = 7
            elif ss != 3:
                self.wr(self.HL, self.getreg(ss)); t = 7
        elif grp == 2 and ss == 0:                     # MVI
            v = self.fetch()
            if dd != 3:
                self.setreg(dd, v); t = 7
            else:
                self.wr(self.HL, v); t = 10
        elif grp == 3 and ss in (0, 1):                # INR / DCR
            if dd != 3:
                self.setreg(dd, self.incdec(self.getreg(dd), ss == 1))
            else:
                v = self.incdec(self.rd(self.HL), ss == 1)
                self.wr(self.HL, v); t = 10
        elif op == 0x40:                               # LDA
            self.A = self.rd(self.fetch16()); t = 13
        elif op == 0x41:                               # STA
            self.wr(self.fetch16(), self.A); t = 13
        elif op == 0x42:                               # LXI H
            self.HL = self.fetch16(); t = 10
        elif op == 0x43:                               # LXI SP
            self.SP = self.fetch16(); t = 10
        elif op == 0x44:                               # INX H
            self.HL = (self.HL + 1) & 0xFFFF
        elif grp == 5 and ss == 0:                     # PUSH
            self.push(self.flags_byte() if dd == 3 else self.getreg(dd)); t = 7
        elif grp == 5 and ss == 1:                     # POP
            v = self.pop(); t = 7
            if dd == 3:
                self.S, self.Z, self.CY = v >> 7, (v >> 6) & 1, v & 1
            else:
                self.setreg(dd, v)
        elif grp == 6 and not (op & 8):                # Jcc
            target = self.fetch16(); t = 10
            if self.cond(op & 7):
                self.PC = target
        elif op == 0x70:                               # CALL
            target = self.fetch16(); t = 16
            self.push(self.PC >> 8)
            self.push(self.PC & 0xFF)
            self.PC = target
        elif op in (0x71, 0x72):                       # RET, RETI
            lo = self.pop()
            hi = self.pop()
            self.PC = lo | (hi << 8); t = 10
            if op == 0x72:
                self.IE = 1
        elif op == 0x73:                               # IN
            port = self.fetch(); t = 10
            self.A = self.io_in(port) & 0xFF
            self.trace.append(('I', port | (port << 8), self.A))
        elif op == 0x74:                               # OUT
            port = self.fetch(); t = 10
            self.trace.append(('O', port | (port << 8), self.A))
            self.out.append((port, self.A))
        elif op == 0x04:                               # MUL
            p = self.A * self.B
            self.A, self.B = p & 0xFF, p >> 8
            self.S, self.Z, self.CY = p >> 15, int(p == 0), int(p > 0xFF)
            t = 13
        elif op == 0x02:
            self.IE = 1
        elif op == 0x03:
            self.IE = 0
        elif op == 0x01:                               # HLT
            self.halted = True
        elif op in (0x0E, 0x0F):                       # interrupt entry (as an opcode)
            self.IE = 0; t = 10
            self.push(self.PC >> 8)
            self.push(self.PC & 0xFF)
            self.PC = 0x0010 if op & 1 else 0x0008
        self.tstates += t
        return t

    # ---------------- hardware interrupt ----------------
    def interrupt(self, level):
        """Interrupt request on level 0 or 1.  Returns True if it was accepted."""
        if not self.IE:
            return False
        self.halted = False
        self.IE = 0
        self.push(self.PC >> 8)
        self.push(self.PC & 0xFF)
        self.PC = 0x0010 if level else 0x0008
        self.tstates += 10
        return True

    def run(self, max_instr=100000):
        n = 0
        while not self.halted:
            self.step()
            n += 1
            if n > max_instr:
                raise RuntimeError('program did not reach HLT')
        return n

    def state(self):
        return (f'A={self.A:02X} B={self.B:02X} C={self.C:02X} HL={self.HL:04X} '
                f'SP={self.SP:04X} PC={self.PC:04X} S={self.S} Z={self.Z} CY={self.CY} IE={self.IE}')
