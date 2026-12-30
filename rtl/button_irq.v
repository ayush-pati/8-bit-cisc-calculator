//============================================================================
// button_irq.v  -  one push-button as an interrupt source (the CLEAR key)
//
//   1. Two-flip-flop synchroniser on the button input      (Section 7.8.3)
//   2. Debouncer: the button state is accepted only after the synchronised
//      input has been different from the accepted state for DBTICKS
//      consecutive ticks (counter method, Section 7.8.4)
//   3. An interrupt-request flip-flop that is SET once when the button goes
//      from released to pressed, and CLEARED by the interrupt acknowledge.
//      Holding the button down does not give a second request.
//
// The button connects the input to ground when pressed (pull-up resistor),
// so Btn_n = 0 means "pressed".
//============================================================================
`timescale 1ns/1ps

module button_irq #(parameter DBTICKS = 16)
(
    input  wire Clock,
    input  wire Resetn,
    input  wire Tick,             // debounce time base, 1 clock wide
    input  wire Btn_n,            // push-button, active low
    input  wire IntAck,           // 1 for one clock: request is acknowledged
    output reg  Irq               // interrupt request to the processor
);
    reg        b1, b2;            // synchroniser flip-flops
    wire       Raw;               // synchronised button, 1 = pressed
    reg        State;             // debounced button state, 1 = pressed
    reg  [7:0] Cnt;               // how long Raw has differed from State
    wire       Change;            // the debounced state changes now

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            b1 <= 1'b1;  b2 <= 1'b1;
        end
        else
        begin
            b1 <= Btn_n;  b2 <= b1;
        end

    assign Raw    = ~b2;
    assign Change = Tick & (Raw != State) & (Cnt == DBTICKS - 1);

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)
        begin
            State <= 1'b0;  Cnt <= 8'd0;
        end
        else if (Tick)
        begin
            if (Raw == State)
                Cnt <= 8'd0;                  // nothing new (or a bounce ended)
            else if (Cnt == DBTICKS - 1)
            begin
                State <= Raw;                 // stable long enough: accept it
                Cnt   <= 8'd0;
            end
            else
                Cnt <= Cnt + 8'd1;
        end

    always @(posedge Clock, negedge Resetn)
        if (!Resetn)            Irq <= 1'b0;
        else if (Change & Raw)  Irq <= 1'b1;  // released -> pressed
        else if (IntAck)        Irq <= 1'b0;

endmodule
