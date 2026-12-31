`timescale 1ns/1ps

// =============================================================================
// Module      : maf_arithmetic
// Project     : Moving Average Filter — Individual Assignment
// Student     : Khalil Ghibran (NIM 101032400220, Class TK-48-05)
// University  : Telkom University — Aplikasi Sistem Digital
// Focus       : 10-bit Running-Sum Arithmetic Unit
// Description : Standalone, vendor-free synthesizable Verilog-2001 extraction
//               of the running-sum arithmetic datapath from
//               moving_average_core.sv. Implements the 4-tap running-sum
//               recurrence S[n] = S[n-1] - x[n-4] + x[n] across two sequential
//               FSM-controlled cycles (subtract oldest sample before adding
//               new sample).
//
// Control Protocol & Mutual Exclusivity:
//   - do_sub (FSM state SUB_OLD) and do_add (FSM state ADD_NEW) are expected
//     to be mutually exclusive one-cycle control strobes driven by the external
//     4-state FSM controller, always sequenced subtract-before-add.
//   - Subtracting oldest_sample before adding new_sample keeps the intermediate
//     and final accumulator bounded within [0, 4 * 255 = 1020], fitting safely
//     in 10 unsigned bits without transient overflow.
//   - When {do_sub, do_add} == 2'b00 (e.g., IDLE or OUTPUT), the 10-bit
//     accumulator holds its value.
//   - As a defensive hardware guard against invalid simultaneous assertion
//     ({do_sub, do_add} == 2'b11), op_en = do_sub ^ do_add disables updates
//     so the accumulator holds its state safely without corruption.
//   - Synchronous active-low reset (rst_n == 1'b0) clears sum to 10'd0 with
//     highest priority on the rising clock edge.
// =============================================================================
module maf_arithmetic (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       do_sub,
    input  wire       do_add,
    input  wire [7:0] oldest_sample,
    input  wire [7:0] new_sample,
    output reg   [9:0] sum
);
    reg         op_en;
    reg   [7:0] selected_operand;
    reg   [9:0] operand_ext;
    reg   [9:0] arith_result;
    reg   [9:0] next_sum;

    // Combinational operand multiplexer, shared 10-bit adder/subtractor,
    // and accumulator hold/update selection.
    always @* begin
        // Operation enable is active only when exactly one control strobe is set.
        op_en = do_sub ^ do_add;

        // 2:1 Operand multiplexer selecting oldest_sample (SUB_OLD) or
        // new_sample (ADD_NEW), zero-extended from 8-bit unsigned to 10-bit.
        if (do_sub) begin
            selected_operand = oldest_sample;
        end else if (do_add) begin
            selected_operand = new_sample;
        end else begin
            selected_operand = 8'd0;
        end
        operand_ext = {2'b00, selected_operand};

        // Shared 10-bit unsigned adder/subtractor preserving original RTL math:
        //   SUB_OLD: sum - {2'b00, oldest_sample}
        //   ADD_NEW: sum + {2'b00, new_sample}
        if (do_sub) begin
            arith_result = sum - operand_ext;
        end else begin
            arith_result = sum + operand_ext;
        end

        // Hold accumulator when neither operation is validly enabled.
        next_sum = op_en ? arith_result : sum;
    end

    // 10-bit running-sum accumulator register with synchronous active-low reset.
    always @(posedge clk) begin
        if (!rst_n) begin
            sum <= 10'd0;
        end else begin
            sum <= next_sum;
        end
    end
endmodule
