module core_riscv_ooo
    import core_pkg::*;
(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        cpu_enable,
    output logic[31:0]  imem_addr,     // fetch from current pc and pc + 4
    output logic        imem_req,    
    input  logic[31:0]  imem_rdata1,   // older instruction
    input  logic[31:0]  imem_rdata2,   // younger instruction
    input  logic        imem_ready,
    output logic[31:0]  dmem_addr,
    output logic[31:0]  dmem_wdata,
    output logic[3:0]   dmem_wstrb,
    output logic        dmem_rd_en,
    output logic        dmem_wr_en,
    input  logic[31:0]  dmem_rdata,
    input  logic        dmem_ready,

    output logic [31:0] debug_pc,
    output logic [31:0] debug_instr,
    output logic [31:0] debug_reg_data,
    output logic        debug_halted
);

endmodule