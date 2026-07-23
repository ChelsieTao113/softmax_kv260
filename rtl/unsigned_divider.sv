`timescale 1ns/1ps

// Unsigned radix-2 restoring divider.
// One division takes WIDTH cycles; start is accepted only while idle.
module unsigned_divider #(
    parameter integer WIDTH = 33
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 start,
    input  logic [WIDTH-1:0]     dividend,
    input  logic [WIDTH-1:0]     divisor,
    output logic [WIDTH-1:0]     quotient,
    output logic                 busy,
    output logic                 done,
    output logic                 divide_by_zero
);
    localparam integer COUNT_W = (WIDTH <= 1) ? 1 : $clog2(WIDTH + 1);

    logic [WIDTH-1:0] divisor_r;
    logic [WIDTH-1:0] dividend_r;
    logic [WIDTH:0]   remainder_r;
    logic [WIDTH:0]   shifted_remainder;
    logic [COUNT_W-1:0] count_r;

    always_comb begin
        shifted_remainder = {remainder_r[WIDTH-1:0], dividend_r[WIDTH-1]};
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            quotient       <= '0;
            busy           <= 1'b0;
            done           <= 1'b0;
            divide_by_zero <= 1'b0;
            divisor_r      <= '0;
            dividend_r     <= '0;
            remainder_r    <= '0;
            count_r        <= '0;
        end else begin
            done <= 1'b0;

            if (start && !busy) begin
                quotient       <= '0;
                remainder_r    <= '0;
                dividend_r     <= dividend;
                divisor_r      <= divisor;
                divide_by_zero <= (divisor == '0);

                if (divisor == '0) begin
                    quotient <= {WIDTH{1'b1}};
                    busy     <= 1'b0;
                    done     <= 1'b1;
                    count_r  <= '0;
                end else begin
                    busy    <= 1'b1;
                    count_r <= WIDTH;
                end
            end else if (busy) begin
                dividend_r <= {dividend_r[WIDTH-2:0], 1'b0};

                if (shifted_remainder >= {1'b0, divisor_r}) begin
                    remainder_r <= shifted_remainder - {1'b0, divisor_r};
                    quotient    <= {quotient[WIDTH-2:0], 1'b1};
                end else begin
                    remainder_r <= shifted_remainder;
                    quotient    <= {quotient[WIDTH-2:0], 1'b0};
                end

                if (count_r == 1) begin
                    busy    <= 1'b0;
                    done    <= 1'b1;
                    count_r <= '0;
                end else begin
                    count_r <= count_r - 1'b1;
                end
            end
        end
    end
endmodule
