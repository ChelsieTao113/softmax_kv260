`timescale 1ns/1ps

// KV260 integration wrapper. The datapath is a pair of 16-bit AXI4-Stream
// interfaces; TLAST marks the end of one score/probability row.
module softmax_axis_kv260 #(
    parameter integer MAX_LEN = 256
) (
    input  logic        aclk,
    input  logic        aresetn,

    input  logic [15:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  logic        s_axis_tlast,

    output logic [15:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast,

    output logic        busy,
    output logic        protocol_error
);
    softmax_bf16 #(.MAX_LEN(MAX_LEN)) u_softmax (
        .clk(aclk),
        .rst_n(aresetn),
        .in_data(s_axis_tdata),
        .in_valid(s_axis_tvalid),
        .in_ready(s_axis_tready),
        .in_last(s_axis_tlast),
        .out_data(m_axis_tdata),
        .out_valid(m_axis_tvalid),
        .out_ready(m_axis_tready),
        .out_last(m_axis_tlast),
        .busy(busy),
        .protocol_error(protocol_error)
    );
endmodule
