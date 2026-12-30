//============================================================================
// tb_keypad.v  -  testbench: KEYPAD INPUT (keypad_if) and the CLEAR button
//                 (button_irq)
//
// A model of the 4 x 5 key matrix is connected to the interface: a pressed
// key joins its row line to its column line, and the row lines are pulled
// high.  Every press and every release is given CONTACT BOUNCE (the contact
// opens and closes several times before it settles).
//
//   Test 1  all 20 keys, one after the other.  For each key the testbench
//           checks the key code, that exactly ONE interrupt request is
//           produced, that the acknowledge clears it, and that holding or
//           releasing the key does not produce another request.
//   Test 2  a short noise pulse (shorter than the debounce time) is ignored.
//   Test 3  two keys of the same column pressed at the same moment: the
//           priority encoder reports the key in the lower-numbered row.
//   Test 4  the CLEAR push-button: one request per press, with bounce.
//
// To keep the simulation short the time base is speeded up:
//      Tick every 2^4 = 16 clocks (real circuit: 2^11), debounce = 4 ticks
//      (real circuit: 16 ticks).  The logic is exactly the same.
//
// Run:  iverilog -g2005 -o tb_keypad.vvp tb_keypad.v ../rtl/keypad_if.v
//                ../rtl/button_irq.v ../rtl/glue.v
//       vvp tb_keypad.vvp
//============================================================================
`timescale 1ns/1ps

module tb_keypad;

    parameter DIVBITS = 4, DBTICKS = 4;
    parameter TICK = 500 * 16;                  // tick period in ns

    reg         Clock, Resetn;
    wire        Tick;
    // keypad interface
    reg  [4:0]  Row_n;
    wire [3:0]  Col_n;
    reg         KeyAck;
    wire [4:0]  KeyCode;
    wire        KeyIrq;
    // CLEAR button interface
    reg         Btn_n, ClrAck;
    wire        ClrIrq;

    // the key matrix model
    reg         key_down;         // contact of the first key is closed
    reg  [2:0]  key_row;
    reg  [1:0]  key_col;
    reg         key2_down;        // a second key (Test 3)
    reg  [2:0]  key2_row;
    reg  [1:0]  key2_col;

    integer     checks, errors, r, c, n_irq, n_clr, n_before;
    reg  [15:0] legend;           // two characters naming the key

    tickgen   #(DIVBITS) tg  (Clock, Resetn, Tick);
    keypad_if #(DBTICKS) kp  (.Clock(Clock), .Resetn(Resetn), .Tick(Tick),
                              .Row_n(Row_n), .Col_n(Col_n), .IntAck(KeyAck),
                              .KeyCode(KeyCode), .KeyIrq(KeyIrq));
    button_irq #(DBTICKS) cb (.Clock(Clock), .Resetn(Resetn), .Tick(Tick),
                              .Btn_n(Btn_n), .IntAck(ClrAck), .Irq(ClrIrq));

    initial Clock = 1'b0;
    always #250 Clock = ~Clock;                 // 2 MHz

    //------------------------------------------------------------------
    // key matrix: a row line is low when a closed key connects it to the
    // column that is being driven low
    //------------------------------------------------------------------
    always @(key_down, key_row, key_col, key2_down, key2_row, key2_col, Col_n)
    begin
        Row_n = 5'b11111;                                   // pull-up resistors
        if (key_down  && Col_n[key_col]  == 1'b0) Row_n[key_row]  = 1'b0;
        if (key2_down && Col_n[key2_col] == 1'b0) Row_n[key2_row] = 1'b0;
    end

    // count the interrupt requests (rising edges)
    always @(posedge KeyIrq) n_irq = n_irq + 1;
    always @(posedge ClrIrq) n_clr = n_clr + 1;

    //------------------------------------------------------------------
    // tasks
    //------------------------------------------------------------------
    task check;
        input            ok;
        input [8*80:1]   text;
    begin
        checks = checks + 1;
        if (ok !== 1'b1)
        begin
            errors = errors + 1;
            $display("  FAIL  %0s", text);
        end
    end
    endtask

    // close the contact of the first key, with bounce
    task press;
        input [2:0] row;
        input [1:0] col;
    begin
        key_row = row;  key_col = col;
        key_down = 1'b1;  #(TICK * 1.3);
        key_down = 1'b0;  #(TICK * 0.9);
        key_down = 1'b1;  #(TICK * 2.2);
        key_down = 1'b0;  #(TICK * 1.1);
        key_down = 1'b1;  #(TICK * 0.4);
        key_down = 1'b0;  #(TICK * 0.7);
        key_down = 1'b1;                        // now firmly closed
    end
    endtask

    // open the contact of the first key, with bounce
    task release_key;
    begin
        key_down = 1'b0;  #(TICK * 1.2);
        key_down = 1'b1;  #(TICK * 0.8);
        key_down = 1'b0;  #(TICK * 2.1);
        key_down = 1'b1;  #(TICK * 0.5);
        key_down = 1'b0;                        // now firmly open
    end
    endtask

    // acknowledge pulse, one clock wide (as the processor's INTA does)
    task acknowledge;
    begin
        @(negedge Clock);  KeyAck = 1'b1;
        @(negedge Clock);  KeyAck = 1'b0;
    end
    endtask

    // name of a key, for the printed table
    task name_key;
        input [2:0] row;
        input [1:0] col;
        reg   [4:0] code;
    begin
        code = {row, col};
        case (code)
            5'h10:   legend = " +";
            5'h11:   legend = " -";
            5'h12:   legend = " x";
            5'h13:   legend = " =";
            default: if (code < 10) legend = {8'h20, 8'h30 + {3'b000, code}};          // "0".."9"
                     else           legend = {8'h20, 8'h41 + {3'b000, code} - 8'd10};  // "A".."F"
        endcase
    end
    endtask

    initial
    begin
        $dumpfile("tb_keypad.vcd");
        $dumpvars(0, tb_keypad);
        checks = 0;  errors = 0;  n_irq = 0;  n_clr = 0;
        key_down = 1'b0;  key_row = 3'd0;  key_col = 2'd0;
        key2_down = 1'b0; key2_row = 3'd0; key2_col = 2'd0;
        KeyAck = 1'b0;  ClrAck = 1'b0;  Btn_n = 1'b1;
        Resetn = 1'b0;
        #1100 Resetn = 1'b1;
        #(TICK * 10);
        check(KeyIrq === 1'b0 && n_irq == 0, "no request while no key is pressed");

        $display("--------------------------------------------------------------");
        $display(" Test 1 : all 20 keys (every press and release bounces)");
        $display("--------------------------------------------------------------");
        $display("   key  row col   code   requests");
        for (r = 0; r < 5; r = r + 1)
            for (c = 0; c < 4; c = c + 1)
            begin
                n_before = n_irq;
                press(r, c);
                #(TICK * 30);                               // hold the key
                name_key(r, c);
                check(KeyIrq === 1'b1,                 "request raised after the key is stable");
                check(KeyCode === {r[2:0], c[1:0]},    "key code = {row, column}");
                check(n_irq == n_before + 1,           "exactly one request for the press");
                $display("   %s    %0d   %0d    %hh      %0d      %0s", legend, r, c, KeyCode,
                         n_irq - n_before,
                         (KeyCode === {r[2:0], c[1:0]} && n_irq == n_before + 1) ? "ok" : "FAIL");
                acknowledge;
                check(KeyIrq === 1'b0,                 "acknowledge clears the request");
                #(TICK * 30);                               // keep holding
                check(n_irq == n_before + 1,           "no second request while the key is held");
                release_key;
                #(TICK * 30);
                check(n_irq == n_before + 1,           "no request when the key is released");
            end

        $display("--------------------------------------------------------------");
        $display(" Test 2 : a noise pulse shorter than the debounce time");
        $display("--------------------------------------------------------------");
        n_before = n_irq;
        key_row = 3'd2;  key_col = 2'd1;
        key_down = 1'b1;  #(TICK * 2.5);  key_down = 1'b0;  // 2.5 ticks < 4 ticks
        #(TICK * 30);
        check(n_irq == n_before, "no request for a 2.5-tick pulse");
        $display("   pulse of 2.5 ticks on key 9 : %0d requests  %0s", n_irq - n_before,
                 (n_irq == n_before) ? "ok" : "FAIL");

        $display("--------------------------------------------------------------");
        $display(" Test 3 : two keys of the same column pressed together");
        $display("--------------------------------------------------------------");
        n_before = n_irq;
        key_row  = 3'd1;  key_col  = 2'd0;                      // key 4 (row 1, column 0)
        key2_row = 3'd3;  key2_col = 2'd0;                      // key C (row 3, column 0)
        key_down = 1'b1;  key2_down = 1'b1;                     // both closed at the same moment
        #(TICK * 30);
        check(KeyIrq === 1'b1 && KeyCode === 5'h04 && n_irq == n_before + 1,
              "keys 4 and C together give code 04h (row 1 has priority over row 3)");
        $display("   keys 4 and C together : code %hh, %0d request  %0s", KeyCode, n_irq - n_before,
                 (KeyCode === 5'h04 && n_irq == n_before + 1) ? "ok" : "FAIL");
        acknowledge;
        key2_down = 1'b0;
        release_key;
        #(TICK * 30);

        $display("--------------------------------------------------------------");
        $display(" Test 4 : the CLEAR push-button (button_irq)");
        $display("--------------------------------------------------------------");
        Btn_n = 1'b0;  #(TICK * 1.3);  Btn_n = 1'b1;  #(TICK * 0.9);    // bounce
        Btn_n = 1'b0;  #(TICK * 2.2);  Btn_n = 1'b1;  #(TICK * 1.1);
        Btn_n = 1'b0;                                                   // pressed
        #(TICK * 30);
        check(ClrIrq === 1'b1 && n_clr == 1, "one request after the button is stable");
        @(negedge Clock);  ClrAck = 1'b1;
        @(negedge Clock);  ClrAck = 1'b0;
        check(ClrIrq === 1'b0, "acknowledge clears the request");
        #(TICK * 30);
        check(n_clr == 1, "no second request while the button is held");
        Btn_n = 1'b1;  #(TICK * 1.2);  Btn_n = 1'b0;  #(TICK * 0.8);    // bounce
        Btn_n = 1'b1;                                                   // released
        #(TICK * 30);
        check(n_clr == 1, "no request when the button is released");
        Btn_n = 1'b0;  #(TICK * 2.5);  Btn_n = 1'b1;                    // short noise pulse
        #(TICK * 30);
        check(n_clr == 1, "no request for a 2.5-tick noise pulse");
        $display("   press with bounce, hold, release, noise pulse : %0d request in total  %0s",
                 n_clr, (n_clr == 1) ? "ok" : "FAIL");

        $display("--------------------------------------------------------------");
        $display(" %0d checks, %0d errors   (%0d key requests in total)", checks, errors, n_irq);
        if (errors == 0) $display(" RESULT: tb_keypad PASSED");
        else             $display(" RESULT: tb_keypad FAILED");
        $finish;
    end

endmodule
