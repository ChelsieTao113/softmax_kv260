`timescale 1ns/1ps

`include "D:/FPT/softmax_kv260/tb/vectors/vector_params.svh"

module tb_softmax_bf16;
    localparam integer MAX_LEN = 256;
    localparam integer NUM_ROWS = `SOFTMAX_TB_NUM_ROWS;
    localparam integer TOTAL_VALUES = `SOFTMAX_TB_TOTAL_VALUES;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [15:0] in_data;
    logic in_valid;
    logic in_ready;
    logic in_last;
    logic [15:0] out_data;
    logic out_valid;
    logic out_ready;
    logic out_last;
    logic busy;
    logic protocol_error;

    logic [15:0] input_mem [0:TOTAL_VALUES-1];
    logic [15:0] expected_mem [0:TOTAL_VALUES-1];
    logic [15:0] row_lengths [0:NUM_ROWS-1];

    integer row;
    integer item;
    integer base;
    integer errors;
    integer stall_counter;

    always #5 clk = ~clk;

    softmax_bf16 #(.MAX_LEN(MAX_LEN)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .in_data(in_data),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_last(in_last),
        .out_data(out_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_last(out_last),
        .busy(busy),
        .protocol_error(protocol_error)
    );

    task automatic send_word(input logic [15:0] word, input logic last);
        begin
            @(negedge clk);
            in_data  = word;
            in_last  = last;
            in_valid = 1'b1;
            @(posedge clk);
            while (!in_ready) @(posedge clk);
            @(negedge clk);
            in_valid = 1'b0;
            in_last  = 1'b0;
            in_data  = '0;
        end
    endtask

    task automatic receive_row(input integer start_index, input integer length);
        integer received;
        begin
            received = 0;
            stall_counter = 0;
            while (received < length) begin
                @(negedge clk);
                // Deterministic backpressure checks output stability and handshaking.
                out_ready = ((stall_counter % 4) != 0);
                stall_counter = stall_counter + 1;
                @(posedge clk);
                if (out_valid && out_ready) begin
                    if (out_data !== expected_mem[start_index + received]) begin
                        $display("ERROR row=%0d item=%0d got=%h expected=%h",
                                 row, received, out_data,
                                 expected_mem[start_index + received]);
                        errors = errors + 1;
                    end
                    if (out_last !== (received == length - 1)) begin
                        $display("ERROR out_last row=%0d item=%0d got=%b",
                                 row, received, out_last);
                        errors = errors + 1;
                    end
                    received = received + 1;
                end
            end
            @(negedge clk);
            out_ready = 1'b0;
        end
    endtask

    initial begin
$readmemh(
    "D:/FPT/softmax_kv260/tb/vectors/input.mem",
    input_mem
);

$readmemh(
    "D:/FPT/softmax_kv260/tb/vectors/expected.mem",
    expected_mem
);

$readmemh(
    "D:/FPT/softmax_kv260/tb/vectors/row_lengths.mem",
    row_lengths
);

        in_data  = '0;
        in_valid = 1'b0;
        in_last  = 1'b0;
        out_ready = 1'b0;
        errors = 0;
        base = 0;

        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        for (row = 0; row < NUM_ROWS; row = row + 1) begin
            for (item = 0; item < row_lengths[row]; item = item + 1)
                send_word(input_mem[base + item], item == row_lengths[row] - 1);
            receive_row(base, row_lengths[row]);
            base = base + row_lengths[row];
        end

        if (protocol_error) begin
            $display("ERROR protocol_error asserted unexpectedly");
            errors = errors + 1;
        end
        if (errors == 0)
            $display("PASS: %0d rows, %0d values", NUM_ROWS, TOTAL_VALUES);
        else
            $display("FAIL: %0d errors", errors);
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "timeout");
    end
endmodule
