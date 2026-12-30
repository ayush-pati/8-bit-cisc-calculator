//============================================================================
// tb_cosim.v  -  co-simulation harness (used by run_cosim.py)
//
// Runs whatever program is in the Flash-ROM model until the processor
// executes HLT.  It prints one line for every bus cycle and, at the end, the
// processor state and the number of T-states.  run_cosim.py compares these
// lines with the output of the Python reference model ap8_iss.py.
//
//      BUS R aaaa dd      memory read          BUS W aaaa dd    memory write
//      BUS I aaaa dd      I/O read             BUS O aaaa dd    I/O write
//      END A=.. B=.. C=.. HL=.... SP=.... PC=.... S=. Z=. CY=. IE=.
//      TSTATES n
//============================================================================
`timescale 1ns/1ps

module tb_cosim;

    reg         Clock, Resetn;
    wire [7:0]  Out0, Out1, Out2, Out3;       // output ports (not used here)
    wire [15:0] A;                            // address bus
    wire [7:0]  D;                            // data bus
    wire        RD_n, WR_n, IO_M, INTA0_n, INTA1_n, Halt, Irq0, Irq1;
    integer     tcount;                       // number of T-states since reset

    // processor + ROM + RAM; the four input ports hold fixed values and no
    // interrupt is requested
    cpu_testbed tbd (Clock, Resetn, 8'h3C, 8'hA5, 8'h0F, 8'hF0, Out0, Out1, Out2, Out3,
                     1'b0, 1'b0, Irq0, Irq1, A, D, RD_n, WR_n, IO_M, INTA0_n, INTA1_n, Halt);

    always #250 Clock = ~Clock;               // 2 MHz

    initial
    begin
        Clock = 1'b0;  Resetn = 1'b0;  tcount = 0;
        #600 Resetn = 1'b1;
    end

    // a read or write strobe is low during T2; sample the buses at the end of T2
    always @(posedge Clock)
        if (Resetn)
        begin
            if (!RD_n) $display("BUS %s %h %h", IO_M ? "I" : "R", A, D);
            if (!WR_n) $display("BUS %s %h %h", IO_M ? "O" : "W", A, D);
            tcount = tcount + 1;
            if (Halt)
            begin
                $display("END A=%h B=%h C=%h HL=%h SP=%h PC=%h S=%b Z=%b CY=%b IE=%b",
                         tbd.cpu.datapath.A, tbd.cpu.datapath.B, tbd.cpu.datapath.C,
                         tbd.cpu.datapath.HL, tbd.cpu.datapath.SP, tbd.cpu.datapath.PC,
                         tbd.cpu.datapath.FS, tbd.cpu.datapath.FZ, tbd.cpu.datapath.FC,
                         tbd.cpu.control.IE);
                $display("TSTATES %0d", tcount);
                $finish;
            end
            if (tcount > 2000000)
            begin
                $display("TIMEOUT");
                $finish;
            end
        end

endmodule
