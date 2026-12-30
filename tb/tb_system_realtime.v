//============================================================================
// tb_system_realtime.v  -  the complete calculator with its REAL time base
//
// tb_system.v speeds the time base up to keep the simulation short.  Here
// calc_system is used with its default parameters, exactly as the circuit
// would be built:
//      4 MHz oscillator -> 2 MHz system clock
//      Tick = 2 MHz / 2^11 = 976.6 Hz  (1.024 ms)
//      debounce time = 16 ticks = 16.4 ms
// One calculation,  7 x 6 = ,  is typed with realistic contact bounce (a few
// milliseconds) and realistic key-hold times (tens of milliseconds).
//
// The testbench checks the result (2Ah) and measures:
//      - the time from the first contact to the interrupt request
//      - the time the processor needs to service a key
//      - the refresh rate of the multiplexed display
//
// Run:  see run_all.sh   (ROM model used: fw/calc_rom.v).  About 0.4 s of
//       circuit time is simulated, so this testbench takes the longest.
//============================================================================
`timescale 1ns/1ps

module tb_system_realtime;

    parameter MS = 1000000;                     // one millisecond in ns

    reg         Osc, RstIn_n, ClrBtn_n;
    reg  [4:0]  KRow_n;
    wire [3:0]  KCol_n;
    wire [6:0]  Seg;
    wire [3:0]  Dig;
    wire        Halt;

    reg         key_down;
    reg  [2:0]  key_row;
    reg  [1:0]  key_col;
    reg  [6:0]  seen3, seen2, seen1, seen0;

    integer     checks, errors, n_halt;
    integer     t_contact, t_request, t_done, t_dig0, refresh_ns;
    reg  [31:0] text;

    calc_system dut                             // default parameters: the real circuit
    (
        .Osc(Osc), .RstIn_n(RstIn_n), .KRow_n(KRow_n), .KCol_n(KCol_n),
        .ClrBtn_n(ClrBtn_n), .Seg(Seg), .Dig(Dig), .Halt(Halt)
    );

    initial Osc = 1'b0;
    always #125 Osc = ~Osc;                     // 4 MHz

    always @(key_down, key_row, key_col, KCol_n)
    begin
        KRow_n = 5'b11111;
        if (key_down && KCol_n[key_col] == 1'b0) KRow_n[key_row] = 1'b0;
    end

    always @(posedge Halt) n_halt = n_halt + 1;

    // times of the interrupt request and of the end of the service routine
    // (t_request, t_done, t_dig0, refresh_ns and the "seen" registers are
    //  written only by the always blocks below)
    always @(posedge dut.INT1) t_request = $time;
    always @(posedge Halt)     t_done    = $time;

    // refresh period of the display = time between two activations of digit 0
    always @(posedge Dig[0])
    begin
        refresh_ns = $time - t_dig0;
        t_dig0 = $time;
    end

    always @(posedge dut.Clock)
        case (Dig)
            4'b0001: seen0 = Seg;
            4'b0010: seen1 = Seg;
            4'b0100: seen2 = Seg;
            4'b1000: seen3 = Seg;
            default: begin seen3 = 7'd0; seen2 = 7'd0; seen1 = 7'd0; seen0 = 7'd0; end
        endcase

    function [7:0] seg2char;
        input [6:0] p;
        case (p)
            7'b1111110: seg2char = "0";    7'b0110000: seg2char = "1";
            7'b1101101: seg2char = "2";    7'b1111001: seg2char = "3";
            7'b0110011: seg2char = "4";    7'b1011011: seg2char = "5";
            7'b1011111: seg2char = "6";    7'b1110000: seg2char = "7";
            7'b1111111: seg2char = "8";    7'b1111011: seg2char = "9";
            7'b1110111: seg2char = "A";    7'b0011111: seg2char = "b";
            7'b1001110: seg2char = "C";    7'b0111101: seg2char = "d";
            7'b1001111: seg2char = "E";    7'b1000111: seg2char = "F";
            7'b0000001: seg2char = "-";    7'b0000000: seg2char = " ";
            default:    seg2char = "?";
        endcase
    endfunction

    // press a key for about 60 ms, with bounce, then leave it up for 40 ms
    task press;
        input [4:0]      code;
        input [31:0]     want;
        input [8*24:1]   note;
        integer          h0;
    begin
        h0 = n_halt;
        key_row = code[4:2];  key_col = code[1:0];
        t_contact = $time;
        key_down = 1'b1;  #(0.7 * MS);                      // bounce on closing: 5 ms
        key_down = 1'b0;  #(1.3 * MS);
        key_down = 1'b1;  #(1.6 * MS);
        key_down = 1'b0;  #(0.9 * MS);
        key_down = 1'b1;  #(0.3 * MS);
        key_down = 1'b0;  #(0.2 * MS);
        key_down = 1'b1;                                    // firmly closed
        wait (n_halt > h0);
        #(35 * MS);
        key_down = 1'b0;  #(1.1 * MS);                      // bounce on opening
        key_down = 1'b1;  #(0.6 * MS);
        key_down = 1'b0;
        #(40 * MS);
        text = {seg2char(seen3), seg2char(seen2), seg2char(seen1), seg2char(seen0)};
        checks = checks + 1;
        if (text !== want) errors = errors + 1;
        $display("  %0s  key %0s : display \"%s\"   first contact -> request %0d.%03d ms,  service time %0d us",
                 (text === want) ? "ok  " : "FAIL", note, text,
                 (t_request - t_contact) / MS, ((t_request - t_contact) % MS) / 1000,
                 (t_done - t_request) / 1000);
    end
    endtask

    initial
    begin
        $dumpfile("tb_system_realtime.vcd");
        // only the slow signals are dumped (the clock would make the file huge)
        $dumpvars(0, key_down, KRow_n, KCol_n, Seg, Dig, Halt, RstIn_n);
        checks = 0;  errors = 0;  n_halt = 0;  t_contact = 0;
        key_down = 1'b0;  key_row = 3'd0;  key_col = 2'd0;  ClrBtn_n = 1'b1;

        $display("--------------------------------------------------------------");
        $display(" tb_system_realtime : 7 x 6 = with the real time base");
        $display("--------------------------------------------------------------");
        RstIn_n = 1'b0;
        #(2 * MS) RstIn_n = 1'b1;
        wait (n_halt > 0);
        #(10 * MS);

        press(5'h07, "   7", "7");
        press(5'h12, "   7", "x");
        press(5'h06, "   6", "6");
        press(5'h13, "  2A", "=");

        checks = checks + 1;
        if (refresh_ns != 4096000) errors = errors + 1;
        $display("  %0s  display refresh period %0d.%03d ms  (4 digits x 1.024 ms = 244 Hz)",
                 (refresh_ns == 4096000) ? "ok  " : "FAIL", refresh_ns / MS, (refresh_ns % MS) / 1000);

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display(" RESULT: tb_system_realtime PASSED");
        else             $display(" RESULT: tb_system_realtime FAILED");
        $finish;
    end

endmodule
