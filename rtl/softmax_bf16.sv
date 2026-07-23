`timescale 1ns/1ps

// Row-wise Softmax accelerator with bf16 streaming I/O.
//
// Input protocol:
//   * A row contains 1..MAX_LEN elements.
//   * in_last marks the final accepted element of the row.
//   * Data is accepted on in_valid && in_ready.
//   * The input score is expected to include the Attention scale (1/sqrt(d_k)).
//
// Output protocol:
//   * Output order matches input order.
//   * out_last marks the final element of the row.
//   * Output remains stable while out_valid && !out_ready.
//
// Numeric path:
//   bf16 score -> signed Q8.8 -> stable Softmax -> unsigned Q1.16 -> bf16.
// The maximum and exponent sums stay on chip. A single iterative reciprocal is
// calculated per row, after which one result can be retired per cycle.
module softmax_bf16 #(
    parameter integer MAX_LEN = 256
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic [15:0] in_data,
    input  logic        in_valid,
    output logic        in_ready,
    input  logic        in_last,

    output logic [15:0] out_data,
    output logic        out_valid,
    input  logic        out_ready,
    output logic        out_last,

    output logic        busy,
    output logic        protocol_error
);
    localparam integer PTR_W = (MAX_LEN <= 1) ? 1 : $clog2(MAX_LEN);
    localparam integer LEN_W = $clog2(MAX_LEN + 1);
    localparam integer SUM_W = 17 + $clog2(MAX_LEN);
    localparam integer DIV_W = 33;
    localparam logic [PTR_W-1:0] LAST_ADDR = MAX_LEN - 1;

    typedef enum logic [2:0] {
        S_COLLECT,
        S_EXP_PRIME,
        S_EXP_SUM,
        S_EXP_DRAIN,
        S_RECIP_START,
        S_RECIP_WAIT,
        S_OUTPUT_PRIME,
        S_OUTPUT
    } state_t;

    state_t state_r;
    // Scores and exponentials have disjoint lifetimes, so one 17-bit on-chip
    // memory is reused for both. Registered reads allow block-RAM inference.
    (* ram_style = "block" *) logic [16:0] data_mem [0:MAX_LEN-1];

    logic [PTR_W-1:0] wr_ptr_r;
    logic [PTR_W-1:0] rd_ptr_r;
    logic [LEN_W-1:0] row_len_r;
    logic signed [15:0] max_score_r;
    logic [SUM_W-1:0] sum_r;
    logic [32:0] reciprocal_r;

    logic signed [15:0] input_q8_8;
    logic signed [15:0] current_score_r;
    logic [16:0] current_exp_r;
    logic [16:0] delta_mag;
    logic [16:0] exp_value;
    logic        exp_in_valid;
    logic        exp_out_valid;
    logic [PTR_W-1:0] exp_addr_pipe1_r;
    logic [PTR_W-1:0] exp_addr_pipe2_r;

    logic divider_start;
    logic divider_busy;
    logic divider_done;
    logic divider_div0;
    logic [32:0] divider_quotient;
    logic [32:0] divider_divisor;

    logic [49:0] probability_product;
    logic [49:0] probability_product_rounded;
    logic [33:0] probability_rounded;
    logic [16:0] probability_q1_16;
    logic [LEN_W-1:0] accepted_row_length;

    // Convert bf16 to signed Q8.8 with saturation. Subnormals round to zero;
    // infinities and NaNs saturate according to their sign.
    function automatic signed [15:0] bf16_to_q8_8(input logic [15:0] value);
        integer exponent;
        integer shift;
        integer magnitude;
        integer mantissa;
        begin
            exponent = value[14:7];
            mantissa = {1'b1, value[6:0]};
            magnitude = 0;

            if (exponent == 0) begin
                magnitude = 0;
            end else if (exponent == 255) begin
                magnitude = 32768;
            end else begin
                shift = exponent - 126;
                if (shift >= 9)
                    magnitude = 32768;
                else if (shift >= 0)
                    magnitude = mantissa << shift;
                else if (shift > -16)
                    magnitude = mantissa >> (-shift);
                else
                    magnitude = 0;
            end

            if (value[15]) begin
                if (magnitude >= 32768)
                    bf16_to_q8_8 = -16'sd32768;
                else
                    bf16_to_q8_8 = -magnitude;
            end else begin
                if (magnitude >= 32767)
                    bf16_to_q8_8 = 16'sd32767;
                else
                    bf16_to_q8_8 = magnitude;
            end
        end
    endfunction

    // Convert unsigned Q1.16 in the range [0, 1] to bf16, round-to-nearest-even.
    function automatic [15:0] q1_16_to_bf16(input logic [16:0] value);
        integer i;
        integer msb;
        integer shift;
        integer exponent;
        integer significand;
        integer remainder;
        integer half;
        integer mask;
        begin
            if (value == 0) begin
                q1_16_to_bf16 = 16'h0000;
            end else begin
                msb = 0;
                for (i = 0; i <= 16; i = i + 1)
                    if (value[i]) msb = i;

                exponent = msb + 111; // (msb - 16) + bf16 bias 127
                if (msb >= 7) begin
                    shift       = msb - 7;
                    significand = value >> shift;
                    if (shift > 0) begin
                        mask      = (1 << shift) - 1;
                        remainder = value & mask;
                        half      = 1 << (shift - 1);
                        if ((remainder > half) ||
                            ((remainder == half) && (significand & 1)))
                            significand = significand + 1;
                    end
                end else begin
                    significand = value << (7 - msb);
                end

                if (significand >= 256) begin
                    significand = significand >> 1;
                    exponent    = exponent + 1;
                end
                q1_16_to_bf16 = {1'b0, exponent[7:0], significand[6:0]};
            end
        end
    endfunction

    assign input_q8_8  = bf16_to_q8_8(in_data);
    assign accepted_row_length =
        {{(LEN_W-PTR_W){1'b0}}, wr_ptr_r} + {{(LEN_W-1){1'b0}}, 1'b1};
    assign delta_mag = (max_score_r >= current_score_r)
                     ? $unsigned(max_score_r - current_score_r)
                     : 17'd0;

    assign exp_in_valid = (state_r == S_EXP_SUM);

    softmax_exp_approx u_exp (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(exp_in_valid),
        .delta_mag_q8_8(delta_mag),
        .out_valid(exp_out_valid),
        .exp_q1_16(exp_value)
    );

    assign divider_start   = (state_r == S_RECIP_START);
    assign divider_divisor = {{(DIV_W-SUM_W){1'b0}}, sum_r};

    unsigned_divider #(.WIDTH(DIV_W)) u_divider (
        .clk(clk),
        .rst_n(rst_n),
        .start(divider_start),
        .dividend(33'h1_0000_0000),
        .divisor(divider_divisor),
        .quotient(divider_quotient),
        .busy(divider_busy),
        .done(divider_done),
        .divide_by_zero(divider_div0)
    );

    always_comb begin
        probability_product = {{33{1'b0}}, current_exp_r} *
                              {{17{1'b0}}, reciprocal_r};
        probability_product_rounded = probability_product + 50'd32768;
        probability_rounded = probability_product_rounded[49:16];
        if (probability_rounded >= 34'd65536)
            probability_q1_16 = 17'd65536;
        else
            probability_q1_16 = probability_rounded[16:0];
    end

    assign in_ready  = (state_r == S_COLLECT);
    assign out_valid = (state_r == S_OUTPUT);
    assign out_data  = q1_16_to_bf16(probability_q1_16);
    assign out_last  = (state_r == S_OUTPUT) &&
                       ({{(LEN_W-PTR_W){1'b0}}, rd_ptr_r} + 1'b1 == row_len_r);
    assign busy      = (state_r != S_COLLECT) || (wr_ptr_r != 0);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r        <= S_COLLECT;
            wr_ptr_r       <= '0;
            rd_ptr_r       <= '0;
            row_len_r      <= '0;
            max_score_r    <= -16'sd32768;
            sum_r          <= '0;
            reciprocal_r   <= '0;
            current_score_r <= '0;
            current_exp_r   <= '0;
            exp_addr_pipe1_r <= '0;
            exp_addr_pipe2_r <= '0;
            protocol_error <= 1'b0;
        end else begin
            case (state_r)
                S_COLLECT: begin
                    if (in_valid && in_ready) begin
                        data_mem[wr_ptr_r] <= {input_q8_8[15], input_q8_8};
                        if (in_data[14:7] == 8'hff)
                            protocol_error <= 1'b1;
                        if ((wr_ptr_r == 0) || (input_q8_8 > max_score_r))
                            max_score_r <= input_q8_8;

                        if (in_last || (wr_ptr_r == LAST_ADDR)) begin
                            row_len_r <= accepted_row_length;
                            rd_ptr_r  <= '0;
                            sum_r     <= '0;
                            state_r   <= S_EXP_PRIME;
                            if (!in_last)
                                // Force completion to avoid overwriting the RAM.
                                protocol_error <= 1'b1;
                        end else begin
                            wr_ptr_r <= wr_ptr_r + 1'b1;
                        end
                    end
                end

                S_EXP_PRIME: begin
                    current_score_r  <= $signed(data_mem[0][15:0]);
                    rd_ptr_r         <= '0;
                    exp_addr_pipe1_r <= '0;
                    exp_addr_pipe2_r <= '0;
                    state_r          <= S_EXP_SUM;
                end

                // Feed one score per cycle into the pipelined exponent unit.
                // Returned exponent values are written back and accumulated while
                // following scores are already moving through the pipeline.
                S_EXP_SUM: begin
                    exp_addr_pipe1_r <= rd_ptr_r;
                    exp_addr_pipe2_r <= exp_addr_pipe1_r;

                    if (exp_out_valid) begin
                        data_mem[exp_addr_pipe2_r] <= exp_value;
                        sum_r <= sum_r + {{(SUM_W-17){1'b0}}, exp_value};
                    end

                    if ({{(LEN_W-PTR_W){1'b0}}, rd_ptr_r} + 1'b1 == row_len_r) begin
                        state_r <= S_EXP_DRAIN;
                    end else begin
                        current_score_r <= $signed(data_mem[rd_ptr_r + 1'b1][15:0]);
                        rd_ptr_r <= rd_ptr_r + 1'b1;
                    end
                end

                // Drain the final exponent values after the last score was issued.
                S_EXP_DRAIN: begin
                    exp_addr_pipe2_r <= exp_addr_pipe1_r;

                    if (exp_out_valid) begin
                        data_mem[exp_addr_pipe2_r] <= exp_value;
                        sum_r <= sum_r + {{(SUM_W-17){1'b0}}, exp_value};

                        if ({{(LEN_W-PTR_W){1'b0}}, exp_addr_pipe2_r} + 1'b1 == row_len_r) begin
                            rd_ptr_r <= '0;
                            state_r  <= S_RECIP_START;
                        end
                    end
                end

                S_RECIP_START: begin
                    state_r <= S_RECIP_WAIT;
                end

                S_RECIP_WAIT: begin
                    if (divider_done) begin
                        reciprocal_r <= divider_quotient;
                        rd_ptr_r     <= '0;
                        if (divider_div0) begin
                            protocol_error <= 1'b1;
                            state_r        <= S_COLLECT;
                            wr_ptr_r       <= '0;
                            max_score_r    <= -16'sd32768;
                        end else begin
                            state_r <= S_OUTPUT_PRIME;
                        end
                    end
                end

                S_OUTPUT_PRIME: begin
                    current_exp_r <= data_mem[0];
                    rd_ptr_r      <= '0;
                    state_r       <= S_OUTPUT;
                end

                S_OUTPUT: begin
                    if (out_valid && out_ready) begin
                        if (out_last) begin
                            state_r      <= S_COLLECT;
                            wr_ptr_r     <= '0;
                            rd_ptr_r     <= '0;
                            row_len_r    <= '0;
                            max_score_r  <= -16'sd32768;
                            sum_r        <= '0;
                            reciprocal_r <= '0;
                        end else begin
                            current_exp_r <= data_mem[rd_ptr_r + 1'b1];
                            rd_ptr_r <= rd_ptr_r + 1'b1;
                        end
                    end
                end

                default: state_r <= S_COLLECT;
            endcase
        end
    end
endmodule
