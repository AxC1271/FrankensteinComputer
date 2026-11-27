module lsu
    import core_pkg::*;    
(
    input  logic        clk,
    input  logic        rst_n,

    // From issue queue
    input  logic        issue_valid,
    input  logic        is_load,
    input  logic        is_store,

    input  logic [31:0] base_addr,
    input  logic [31:0] store_data,
    input  logic [31:0] imm,

    input  logic [4:0]  rob_idx,
    input  logic [5:0]  pdst,

    output logic        result_valid,
    output logic [31:0] result_data,
    output logic [4:0]  result_rob_idx,
    output logic [5:0]  result_pdst,

    output logic        mem_read,
    output logic        mem_write,
    output logic [31:0] mem_addr,
    output logic [31:0] mem_wdata,
    input  logic [31:0] mem_rdata
);

endmodule