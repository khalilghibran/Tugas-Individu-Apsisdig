`timescale 1ns/1ps

// =============================================================================
// Testbench   : tb_maf_arithmetic
// Student     : Khalil Ghibran (NIM 101032400220, Class TK-48-05)
// Target DUT  : maf_arithmetic (10-bit Running-Sum Arithmetic Unit)
// Description : Self-checking testbench verifying maf_arithmetic against an
//               independent golden reference model across 11 test categories:
//                 T01 Reset initialization & priority over enables
//                 T02 Addition operations (including 0->4->12->24->40 & carries)
//                 T03 Subtraction operations (including 40-4=36 & borrows)
//                 T04 Accumulator holding (idle/output & defensive 2'b11 guard)
//                 T05 Zero-valued samples
//                 T06 Maximum-valued samples (255)
//                 T07 Multiple consecutive operations
//                 T08 Maximum valid accumulation of 1020
//                 T09 Removal of oldest sample before adding new sample
//                 T10 Reset during processing (SUB_OLD / ADD_NEW / OUTPUT)
//                 T11 Randomized valid arithmetic transactions (13 golden
//                     scenarios + 1,000 randomized sliding-window transactions)
// =============================================================================
module tb_maf_arithmetic;
    // Category indices
    localparam integer CAT_RESET_INIT    = 0;
    localparam integer CAT_ADD           = 1;
    localparam integer CAT_SUB           = 2;
    localparam integer CAT_HOLD          = 3;
    localparam integer CAT_ZERO          = 4;
    localparam integer CAT_MAX_SAMPLE    = 5;
    localparam integer CAT_CONSECUTIVE   = 6;
    localparam integer CAT_MAX_1020      = 7;
    localparam integer CAT_SUB_BEF_ADD   = 8;
    localparam integer CAT_RESET_MID     = 9;
    localparam integer CAT_RANDOMIZED    = 10;
    localparam integer NUM_CATS          = 11;

    reg       clk           = 1'b0;
    reg       rst_n         = 1'b0;
    reg       do_sub        = 1'b0;
    reg       do_add        = 1'b0;
    reg [7:0] oldest_sample = 8'd0;
    reg [7:0] new_sample    = 8'd0;
    wire [9:0] sum;

    maf_arithmetic dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .do_sub        (do_sub),
        .do_add        (do_add),
        .oldest_sample (oldest_sample),
        .new_sample    (new_sample),
        .sum           (sum)
    );

    // 25 MHz target clock (40 ns period, matching group project configuration)
    always #20 clk = ~clk;

    // Independent reference model state
    reg [9:0] ref_sum = 10'd0;
    integer cycle           = 0;
    integer total_checks    = 0;
    integer total_errors    = 0;
    integer scenario_count  = 0;
    integer tx_count        = 0;
    integer cat_checks [0:NUM_CATS-1];
    integer cat_errors [0:NUM_CATS-1];
    reg [8*40-1:0] current_suite = "init";

    // Pseudo-random generator state (LCG for deterministic reproducibility)
    reg [31:0] prng_state = 32'h1010_3240;

    task automatic record_check(input [31:0] cat_id, input [9:0] expected, input [8*120-1:0] desc);
        begin
            total_checks = total_checks + 1;
            cat_checks[cat_id] = cat_checks[cat_id] + 1;
            if (sum !== expected) begin
                total_errors = total_errors + 1;
                cat_errors[cat_id] = cat_errors[cat_id] + 1;
                $display("FAIL [%0s, cycle %0d, t=%0t] %s: expected sum=%0d, got sum=%0d",
                         current_suite, cycle, $time, desc, expected, sum);
                $display("FAIL: Verification mismatch detected.");
                $finish;
            end
        end
    endtask

    // Drive inputs on negedge, sample on posedge + #1, update independent reference model
    task automatic step_cycle(
        input i_rst_n,
        input i_do_sub,
        input i_do_add,
        input [7:0] i_oldest,
        input [7:0] i_new,
        input [31:0] cat_id,
        input [8*120-1:0] desc
    );
        reg [9:0] expected_next;
        begin
            @(negedge clk);
            rst_n         = i_rst_n;
            do_sub        = i_do_sub;
            do_add        = i_do_add;
            oldest_sample = i_oldest;
            new_sample    = i_new;

            @(posedge clk);
            cycle = cycle + 1;
            if (!i_rst_n) begin
                expected_next = 10'd0;
            end else if (i_do_sub && !i_do_add) begin
                expected_next = ref_sum - {2'b00, i_oldest};
            end else if (i_do_add && !i_do_sub) begin
                expected_next = ref_sum + {2'b00, i_new};
            end else begin
                expected_next = ref_sum;
            end
            ref_sum = expected_next;

            #1;
            record_check(cat_id, expected_next, desc);
        end
    endtask

    // Execute one 4-phase filter transaction: IDLE -> SUB_OLD -> ADD_NEW -> OUTPUT
    task automatic run_filter_tx(
        input [7:0] i_oldest,
        input [7:0] i_new,
        input [9:0] exp_after_sub,
        input [9:0] exp_after_add,
        input [31:0] cat_sub,
        input [31:0] cat_add,
        input [31:0] cat_hold
    );
        begin
            // Phase 0: IDLE (hold while FSM captures pending_sample)
            step_cycle(1'b1, 1'b0, 1'b0, i_oldest, i_new, cat_hold, "IDLE hold");
            // Phase 1: SUB_OLD (subtract oldest sample before adding new sample)
            step_cycle(1'b1, 1'b1, 1'b0, i_oldest, i_new, cat_sub, "SUB_OLD subtract oldest");
            if (sum !== exp_after_sub) begin
                $display("FAIL: Golden SUB_OLD mismatch: expected %0d got %0d", exp_after_sub, sum);
                $finish;
            end
            // Phase 2: ADD_NEW (add new sample)
            step_cycle(1'b1, 1'b0, 1'b1, i_oldest, i_new, cat_add, "ADD_NEW add new");
            if (sum !== exp_after_add) begin
                $display("FAIL: Golden ADD_NEW mismatch: expected %0d got %0d", exp_after_add, sum);
                $finish;
            end
            // Phase 3: OUTPUT (hold while maf_io registers sum[9:2])
            step_cycle(1'b1, 1'b0, 1'b0, i_oldest, i_new, cat_hold, "OUTPUT hold");
            tx_count = tx_count + 1;
        end
    endtask

    task automatic write_results_tables;
        integer f_csv, f_md;
        begin
            f_csv = $fopen("results/simulation/testbench_results_table.csv", "w");
            f_md  = $fopen("results/simulation/testbench_results_table.md", "w");

            if (f_csv) begin
                $fdisplay(f_csv, "test_id,category,checks,errors,status");
                $fdisplay(f_csv, "T01,Reset initialization & priority,%0d,%0d,%s", cat_checks[0], cat_errors[0], (cat_errors[0] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T02,Addition operations,%0d,%0d,%s", cat_checks[1], cat_errors[1], (cat_errors[1] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T03,Subtraction operations,%0d,%0d,%s", cat_checks[2], cat_errors[2], (cat_errors[2] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T04,Accumulator holding (idle & 2'b11 guard),%0d,%0d,%s", cat_checks[3], cat_errors[3], (cat_errors[3] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T05,Zero-valued samples,%0d,%0d,%s", cat_checks[4], cat_errors[4], (cat_errors[4] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T06,Maximum-valued samples (255),%0d,%0d,%s", cat_checks[5], cat_errors[5], (cat_errors[5] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T07,Multiple consecutive operations,%0d,%0d,%s", cat_checks[6], cat_errors[6], (cat_errors[6] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T08,Maximum valid accumulation (1020),%0d,%0d,%s", cat_checks[7], cat_errors[7], (cat_errors[7] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T09,Subtract-before-add sequencing,%0d,%0d,%s", cat_checks[8], cat_errors[8], (cat_errors[8] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T10,Reset during processing,%0d,%0d,%s", cat_checks[9], cat_errors[9], (cat_errors[9] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "T11,Randomized valid arithmetic transactions,%0d,%0d,%s", cat_checks[10], cat_errors[10], (cat_errors[10] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_csv, "TOTAL,All test categories,%0d,%0d,%s", total_checks, total_errors, (total_errors == 0) ? "PASS" : "FAIL");
                $fclose(f_csv);
            end

            if (f_md) begin
                $fdisplay(f_md, "# Testbench Results Table — `maf_arithmetic`");
                $fdisplay(f_md, "");
                $fdisplay(f_md, "| Test ID | Test Category | Checks | Errors | Status |");
                $fdisplay(f_md, "|---|---|---:|---:|---|");
                $fdisplay(f_md, "| T01 | Reset initialization & priority | %0d | %0d | %s |", cat_checks[0], cat_errors[0], (cat_errors[0] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T02 | Addition operations | %0d | %0d | %s |", cat_checks[1], cat_errors[1], (cat_errors[1] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T03 | Subtraction operations | %0d | %0d | %s |", cat_checks[2], cat_errors[2], (cat_errors[2] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T04 | Accumulator holding (idle & 2'b11 guard) | %0d | %0d | %s |", cat_checks[3], cat_errors[3], (cat_errors[3] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T05 | Zero-valued samples | %0d | %0d | %s |", cat_checks[4], cat_errors[4], (cat_errors[4] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T06 | Maximum-valued samples (255) | %0d | %0d | %s |", cat_checks[5], cat_errors[5], (cat_errors[5] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T07 | Multiple consecutive operations | %0d | %0d | %s |", cat_checks[6], cat_errors[6], (cat_errors[6] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T08 | Maximum valid accumulation (1020) | %0d | %0d | %s |", cat_checks[7], cat_errors[7], (cat_errors[7] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T09 | Subtract-before-add sequencing | %0d | %0d | %s |", cat_checks[8], cat_errors[8], (cat_errors[8] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T10 | Reset during processing | %0d | %0d | %s |", cat_checks[9], cat_errors[9], (cat_errors[9] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| T11 | Randomized valid arithmetic transactions | %0d | %0d | %s |", cat_checks[10], cat_errors[10], (cat_errors[10] == 0) ? "PASS" : "FAIL");
                $fdisplay(f_md, "| **TOTAL** | **All test categories** | **%0d** | **%0d** | **%s** |", total_checks, total_errors, (total_errors == 0) ? "PASS" : "FAIL");
                $fclose(f_md);
            end
        end
    endtask

    initial begin : main_test
        integer fd, fields;
        integer v_oldest, v_new, v_sub, v_add;
        reg [8*128-1:0] line;
        reg [8*32-1:0]  action, label_text;
        reg [7:0] win [0:3];
        reg [7:0] rnd_s, old_s;
        integer w_idx;
        integer k;

        for (k = 0; k < NUM_CATS; k = k + 1) begin
            cat_checks[k] = 0;
            cat_errors[k] = 0;
        end

        $dumpfile("tb/waveform_maf_arithmetic.vcd");
        $dumpvars(0, dut);

        // =====================================================================
        // SUITE 1: 13 Golden Moving-Average Scenarios (starts with
        // reset_warm_start: 0 -> +4=4 -> +8=12 -> +12=24 -> +16=40 -> -4=36 -> +20=56
        // cleanly positioned in 0 ns .. 1120 ns for GTKWave & VCD figure capture)
        // =====================================================================
        fd = $fopen("tb/test_vectors_arithmetic.txt", "r");
        if (!fd) begin
                        $display("FAIL: Could not open tb/test_vectors_arithmetic.txt");
            $finish;
        end

        while ($fgets(line, fd)) begin
            fields = $sscanf(line, "%s %d %d %d %d %s",
                             action, v_oldest, v_new, v_sub, v_add, label_text);
            if (fields != 6) begin
                                $display("FAIL: Malformed golden vector line: %0s", line);
                $finish;
            end

            case (action)
                "scenario": begin
                    current_suite = label_text;
                    scenario_count = scenario_count + 1;
                end
                "reset": begin
                    step_cycle(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, CAT_RESET_INIT, "scenario sync reset");
                    step_cycle(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, CAT_RESET_INIT, "scenario sync reset hold");
                end
                "idle": begin
                    for (k = 0; k < v_oldest; k = k + 1) begin
                        step_cycle(1'b1, 1'b0, 1'b0, 8'hAA, 8'h55, CAT_HOLD, "idle hold");
                    end
                end
                "tx": begin
                    if (current_suite == "reset_warm_start") begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      (v_oldest != 0) ? CAT_SUB_BEF_ADD : CAT_SUB,
                                      CAT_ADD, CAT_HOLD);
                    end else if (current_suite == "constant_zero") begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      CAT_ZERO, CAT_ZERO, CAT_HOLD);
                    end else if (current_suite == "constant_max") begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      CAT_MAX_SAMPLE,
                                      (v_add == 1020) ? CAT_MAX_1020 : CAT_MAX_SAMPLE,
                                      CAT_HOLD);
                    end else if (current_suite == "arithmetic_boundaries") begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      CAT_SUB_BEF_ADD,
                                      (v_add == 1020) ? CAT_MAX_1020 : CAT_ADD,
                                      CAT_HOLD);
                    end else if (current_suite == "back_to_back") begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      CAT_CONSECUTIVE, CAT_CONSECUTIVE, CAT_HOLD);
                    end else begin
                        run_filter_tx(v_oldest[7:0], v_new[7:0], v_sub[9:0], v_add[9:0],
                                      CAT_RANDOMIZED, CAT_RANDOMIZED, CAT_HOLD);
                    end
                end
                "midreset": begin
                    // Inject synchronous reset in SUB_OLD, ADD_NEW, or OUTPUT phase
                    step_cycle(1'b1, 1'b0, 1'b0, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "pre-midreset IDLE");
                    if (label_text == "SUB_OLD") begin
                        step_cycle(1'b0, 1'b1, 1'b0, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "sync reset during SUB_OLD");
                    end else if (label_text == "ADD_NEW") begin
                        step_cycle(1'b1, 1'b1, 1'b0, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "SUB_OLD before ADD_NEW reset");
                        step_cycle(1'b0, 1'b0, 1'b1, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "sync reset during ADD_NEW");
                    end else begin
                        step_cycle(1'b1, 1'b1, 1'b0, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "SUB_OLD before OUTPUT reset");
                        step_cycle(1'b1, 1'b0, 1'b1, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "ADD_NEW before OUTPUT reset");
                        step_cycle(1'b0, 1'b0, 1'b0, v_oldest[7:0], v_new[7:0], CAT_RESET_MID, "sync reset during OUTPUT");
                    end
                end
                default: begin
                                        $display("FAIL: Unknown vector action: %0s", action);
                    $finish;
                end
            endcase
        end
        $fclose(fd);
        $display("PASS Suite 1 (13 golden moving-average scenarios): %0d scenarios, %0d transactions",
                 scenario_count, tx_count);

        // =====================================================================
        // SUITE 2: Directed Unit Tests (Exact Prompt Table, Carry/Borrow,
        // Hold, Zero, Max 255, Consecutive Ops, Max 1020, Subtract-Before-Add,
        // Reset Priority & Mid-Processing Reset)
        // =====================================================================
        current_suite = "unit_reset_priority";
        step_cycle(1'b0, 1'b1, 1'b0, 8'd123, 8'd200, CAT_RESET_INIT, "reset priority over do_sub");
        step_cycle(1'b0, 1'b0, 1'b1, 8'd123, 8'd200, CAT_RESET_INIT, "reset priority over do_add");
        step_cycle(1'b0, 1'b1, 1'b1, 8'd255, 8'd255, CAT_RESET_INIT, "reset priority over both");

        // Exact example table from specification:
        // Add 4 -> 4, Add 8 -> 12, Add 12 -> 24, Add 16 -> 40, Sub 4 -> 36, Add 20 -> 56
        current_suite = "unit_spec_example_table";
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd4,  CAT_ADD, "spec table: 0 + 4 = 4");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd8,  CAT_ADD, "spec table: 4 + 8 = 12");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd12, CAT_ADD, "spec table: 12 + 12 = 24");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd16, CAT_ADD, "spec table: 24 + 16 = 40");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd4,   8'd20, CAT_SUB, "spec table: 40 - 4 = 36");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd4,   8'd20, CAT_SUB_BEF_ADD, "spec table: 36 + 20 = 56");

        // Hold checks with changing operands + defensive check on simultaneous {1,1}
        current_suite = "unit_hold_and_guard";
        step_cycle(1'b1, 1'b0, 1'b0, 8'hFF, 8'hFF, CAT_HOLD, "hold with 0xFF operands");
        step_cycle(1'b1, 1'b0, 1'b0, 8'hAA, 8'h55, CAT_HOLD, "hold with 0xAA/0x55 operands");
        step_cycle(1'b1, 1'b0, 1'b0, 8'h00, 8'h00, CAT_HOLD, "hold with 0x00 operands");
        step_cycle(1'b1, 1'b1, 1'b1, 8'd56, 8'd99, CAT_HOLD, "defensive hold when both do_sub & do_add high");

        // Zero-valued samples on non-zero accumulator
        current_suite = "unit_zero_samples";
        step_cycle(1'b1, 1'b0, 1'b1, 8'd99, 8'd0, CAT_ZERO, "add zero to non-zero sum");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd0,  8'd99, CAT_ZERO, "subtract zero from non-zero sum");
        step_cycle(1'b0, 1'b0, 1'b0, 8'd0,  8'd0, CAT_RESET_INIT, "reset before boundary tests");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,  8'd0, CAT_ZERO, "add zero to zero");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd0,  8'd0, CAT_ZERO, "sub zero from zero");

        // Carry & borrow propagation across 8-bit/9-bit/10-bit boundaries
        current_suite = "unit_carry_borrow";
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_ADD, "0 + 255 = 255");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd1,   CAT_ADD, "carry bit 7->8: 255 + 1 = 256");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_ADD, "256 + 255 = 511");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd1,   CAT_ADD, "carry bit 8->9: 511 + 1 = 512");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd1,   8'd0,   CAT_SUB, "borrow bit 9->8: 512 - 1 = 511");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_SUB, "511 - 255 = 256");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd1,   8'd0,   CAT_SUB, "borrow bit 8->7: 256 - 1 = 255");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_SUB, "255 - 255 = 0");

        // Max valid accumulation (4 x 255 = 1020), consecutive ops, & subtract-before-add
        current_suite = "unit_max_1020_and_sub_first";
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_CONSECUTIVE, "consecutive add 1: 255");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_CONSECUTIVE, "consecutive add 2: 510");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_CONSECUTIVE, "consecutive add 3: 765");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd255, CAT_MAX_1020,    "reach max accumulation: 1020");
        // Verify subtract-before-add prevents transient 10-bit overflow (>1023)
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd255, CAT_SUB_BEF_ADD, "sub oldest 255 first: 1020 -> 765");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd255, 8'd255, CAT_MAX_1020,    "add new 255 second: 765 -> 1020");
        // Consecutive subtractions back down to 0
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_CONSECUTIVE, "consecutive sub 1: 765");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_CONSECUTIVE, "consecutive sub 2: 510");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_CONSECUTIVE, "consecutive sub 3: 255");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd255, 8'd0,   CAT_CONSECUTIVE, "consecutive sub 4: 0");

        // Explicit reset mid-processing unit check
        current_suite = "unit_reset_during_processing";
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd200, CAT_ADD,       "preload 200");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd180, CAT_ADD,       "preload 380");
        step_cycle(1'b1, 1'b1, 1'b0, 8'd200, 8'd90,  CAT_RESET_MID, "SUB_OLD leaves 180");
        step_cycle(1'b0, 1'b0, 1'b1, 8'd200, 8'd90,  CAT_RESET_MID, "reset cancels pending ADD_NEW -> 0");
        step_cycle(1'b1, 1'b0, 1'b1, 8'd0,   8'd42,  CAT_RESET_MID, "post-reset recovery add 42 -> 42");

        // =====================================================================
        // SUITE 3: 1,000 Randomized Valid 4-Tap Running-Sum Transactions
        // =====================================================================
        current_suite = "suite3_random_1000_tx";
        step_cycle(1'b0, 1'b0, 1'b0, 8'd0, 8'd0, CAT_RESET_INIT, "reset before random stress");
        win[0] = 8'd0; win[1] = 8'd0; win[2] = 8'd0; win[3] = 8'd0;
        w_idx = 0;

        for (k = 0; k < 1000; k = k + 1) begin
            prng_state = (prng_state * 32'd1664525) + 32'd1013904223;
            rnd_s = prng_state[23:16];
            old_s = win[w_idx];
            // Random hold cycle before transaction (50% probability)
            if (prng_state[0]) begin
                step_cycle(1'b1, 1'b0, 1'b0, old_s, rnd_s, CAT_HOLD, "random pre-tx hold");
            end
            // Subtract oldest, then add new sample
            step_cycle(1'b1, 1'b1, 1'b0, old_s, rnd_s, CAT_RANDOMIZED, "random SUB_OLD");
            step_cycle(1'b1, 1'b0, 1'b1, old_s, rnd_s, CAT_RANDOMIZED, "random ADD_NEW");
            win[w_idx] = rnd_s;
            w_idx = (w_idx + 1) & 3;
            // Independent sum check against full 4-element window
            if (sum !== ({2'b00, win[0]} + {2'b00, win[1]} + {2'b00, win[2]} + {2'b00, win[3]})) begin
                $display("FAIL: Independent window sum mismatch at random tx %0d", k);
                $finish;
            end
        end

        // Final check that every test category was actively covered
        for (k = 0; k < NUM_CATS; k = k + 1) begin
            if (cat_checks[k] == 0) begin
                $display("FAIL: Category %0d had zero checks!", k);
                $finish;
            end
        end

        write_results_tables;

        $display("====================================================================");
        $display("PASS: tb_maf_arithmetic complete");
        $display("  Golden scenarios : %0d (%0d 4-phase transactions)", scenario_count, tx_count);
        $display("  Random stress    : 1000 sliding-window transactions");
        $display("  Total cycles     : %0d (sim time = %0t)", cycle, $time);
        $display("  Total checks     : %0d | Errors: %0d | RESULT: PASS", total_checks, total_errors);
        $display("====================================================================");
        $finish;
    end
endmodule
