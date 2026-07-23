`timescale 1ns/1ps

// Two-stage pipelined approximation of exp(delta), for delta <= 0.
// Input delta_mag_q8_8 is -delta in unsigned Q8.8 format.
// Output exp_q1_16 is unsigned Q1.16, where 17'h1_0000 is 1.0.
// Throughput is one value per cycle after pipeline fill.
module softmax_exp_approx (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        in_valid,
    input  logic [16:0] delta_mag_q8_8,
    output logic        out_valid,
    output logic [16:0] exp_q1_16
);
    logic [16:0] quantized_sixteenth_c;
    logic [12:0] integer_part_c;
    logic [3:0]  fraction_part_c;
    logic [16:0] exp_integer_c;
    logic [16:0] exp_fraction_c;
    logic        cutoff_c;

    logic [16:0] exp_integer_r;
    logic [16:0] exp_fraction_r;
    logic        cutoff_r;
    logic        valid_stage1_r;

    logic [33:0] product_c;
    logic [33:0] rounded_product_c;
    logic [16:0] exp_result_c;

    // Stage 1: range reduction and two small LUT lookups.
    always_comb begin
        quantized_sixteenth_c = (delta_mag_q8_8 + 17'd8) >> 4;
        integer_part_c        = quantized_sixteenth_c >> 4;
        fraction_part_c       = quantized_sixteenth_c[3:0];
        cutoff_c              = (quantized_sixteenth_c >= 17'd256);

        case (integer_part_c)
            13'd0:  exp_integer_c = 17'd65536;
            13'd1:  exp_integer_c = 17'd24109;
            13'd2:  exp_integer_c = 17'd8869;
            13'd3:  exp_integer_c = 17'd3263;
            13'd4:  exp_integer_c = 17'd1200;
            13'd5:  exp_integer_c = 17'd442;
            13'd6:  exp_integer_c = 17'd162;
            13'd7:  exp_integer_c = 17'd60;
            13'd8:  exp_integer_c = 17'd22;
            13'd9:  exp_integer_c = 17'd8;
            13'd10: exp_integer_c = 17'd3;
            13'd11: exp_integer_c = 17'd1;
            default: exp_integer_c = 17'd0;
        endcase

        case (fraction_part_c)
            4'd0:  exp_fraction_c = 17'd65536;
            4'd1:  exp_fraction_c = 17'd61565;
            4'd2:  exp_fraction_c = 17'd57835;
            4'd3:  exp_fraction_c = 17'd54331;
            4'd4:  exp_fraction_c = 17'd51039;
            4'd5:  exp_fraction_c = 17'd47947;
            4'd6:  exp_fraction_c = 17'd45042;
            4'd7:  exp_fraction_c = 17'd42313;
            4'd8:  exp_fraction_c = 17'd39750;
            4'd9:  exp_fraction_c = 17'd37341;
            4'd10: exp_fraction_c = 17'd35079;
            4'd11: exp_fraction_c = 17'd32954;
            4'd12: exp_fraction_c = 17'd30957;
            4'd13: exp_fraction_c = 17'd29081;
            4'd14: exp_fraction_c = 17'd27319;
            default: exp_fraction_c = 17'd25664;
        endcase
    end

    // Stage 2 combinational datapath: DSP multiply and rounding.
    always_comb begin
        product_c         = exp_integer_r * exp_fraction_r;
        rounded_product_c = product_c + 34'd32768;
        if (cutoff_r)
            exp_result_c = 17'd0;
        else
            exp_result_c = rounded_product_c[32:16];
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exp_integer_r  <= '0;
            exp_fraction_r <= '0;
            cutoff_r       <= 1'b0;
            valid_stage1_r <= 1'b0;
            exp_q1_16      <= '0;
            out_valid      <= 1'b0;
        end else begin
            valid_stage1_r <= in_valid;
            if (in_valid) begin
                exp_integer_r  <= exp_integer_c;
                exp_fraction_r <= exp_fraction_c;
                cutoff_r       <= cutoff_c;
            end

            out_valid <= valid_stage1_r;
            if (valid_stage1_r)
                exp_q1_16 <= exp_result_c;
        end
    end
endmodule
