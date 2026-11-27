`ifndef CORE_PKG_SV
`define CORE_PKG_SV

package core_pkg;

  localparam int unsigned XLEN        = 32;
  localparam int unsigned ARCH_REGS   = 32;
  localparam int unsigned PHYS_REGS   = 64;
  localparam int unsigned FETCH_WIDTH = 2;
  localparam int unsigned ISSUE_WIDTH = 2;
  localparam int unsigned COMMIT_WIDTH= 2;
  localparam int unsigned ROB_DEPTH   = 32;
  localparam int unsigned IQ_DEPTH    = 16;
  localparam int unsigned LQ_DEPTH    = 8;
  localparam int unsigned SQ_DEPTH    = 8;
  localparam int unsigned GHIST_BITS  = 32;
  localparam int unsigned ROB_GEN_BITS= 8;

  localparam int unsigned ARCH_W = $clog2(ARCH_REGS);
  localparam int unsigned PHYS_W = $clog2(PHYS_REGS);
  localparam int unsigned ROB_W  = $clog2(ROB_DEPTH);
  localparam int unsigned IQ_W   = $clog2(IQ_DEPTH);
  localparam int unsigned LQ_W   = $clog2(LQ_DEPTH);
  localparam int unsigned SQ_W   = $clog2(SQ_DEPTH);

  typedef logic [XLEN-1:0]        word_t;
  typedef logic [ARCH_W-1:0]      arch_reg_t;
  typedef logic [PHYS_W-1:0]      phys_reg_t;
  typedef logic [ROB_W-1:0]       rob_idx_t;
  typedef logic [IQ_W-1:0]        iq_idx_t;
  typedef logic [LQ_W-1:0]        lq_idx_t;
  typedef logic [SQ_W-1:0]        sq_idx_t;
  typedef logic [GHIST_BITS-1:0]  history_t;

  localparam arch_reg_t X0 = '0;
  localparam phys_reg_t P0 = '0;

  typedef struct packed {
    rob_idx_t                  idx;
    logic [ROB_GEN_BITS-1:0]   gen;
  } rob_tag_t;

  typedef enum logic [2:0] {
    FU_ALU     = 3'd0,
    FU_BRANCH  = 3'd1,
    FU_LSU     = 3'd2,
    FU_MULDIV  = 3'd3,
    FU_SYSTEM  = 3'd4
  } fu_t;

  typedef enum logic [3:0] {
    ALU_ADD  = 4'b0000,
    ALU_SUB  = 4'b0001,
    ALU_AND  = 4'b0010,
    ALU_OR   = 4'b0011,
    ALU_XOR  = 4'b0100,
    ALU_SLL  = 4'b0101,
    ALU_SRL  = 4'b0110,
    ALU_SRA  = 4'b0111,
    ALU_SLT  = 4'b1000,
    ALU_SLTU = 4'b1001
  } alu_op_t;

  typedef enum logic [2:0] {
    MD_MUL    = 3'd0,
    MD_MULH   = 3'd1,
    MD_MULHSU = 3'd2,
    MD_MULHU  = 3'd3,
    MD_DIV    = 3'd4,
    MD_DIVU   = 3'd5,
    MD_REM    = 3'd6,
    MD_REMU   = 3'd7
  } muldiv_op_t;

  typedef enum logic [3:0] {
    BR_NONE = 4'd0,
    BR_EQ   = 4'd1,
    BR_NE   = 4'd2,
    BR_LT   = 4'd3,
    BR_GE   = 4'd4,
    BR_LTU  = 4'd5,
    BR_GEU  = 4'd6,
    BR_JAL  = 4'd7,
    BR_JALR = 4'd8
  } branch_op_t;

  typedef enum logic [1:0] {
    SRC_REG  = 2'd0,
    SRC_IMM  = 2'd1,
    SRC_PC   = 2'd2,
    SRC_ZERO = 2'd3
  } operand_sel_t;

  typedef enum logic [1:0] {
    MEM_BYTE = 2'd0,
    MEM_HALF = 2'd1,
    MEM_WORD = 2'd2
  } mem_size_t;

  typedef enum logic [2:0] {
    SYS_NONE   = 3'd0,
    SYS_FENCE  = 3'd1,
    SYS_ECALL  = 3'd2,
    SYS_EBREAK = 3'd3
  } system_op_t;

  typedef enum logic [31:0] {
    EXC_INST_MISALIGNED  = 32'd0,
    EXC_INST_ACCESS     = 32'd1,
    EXC_ILLEGAL_INST    = 32'd2,
    EXC_BREAKPOINT      = 32'd3,
    EXC_LOAD_MISALIGNED = 32'd4,
    EXC_LOAD_ACCESS     = 32'd5,
    EXC_STORE_MISALIGNED= 32'd6,
    EXC_STORE_ACCESS    = 32'd7,
    EXC_ECALL_M         = 32'd11
  } exception_cause_t;

  typedef struct packed {
    logic                valid;
    exception_cause_t    cause;
    word_t               tval;
  } exception_t;

  typedef struct packed {
    logic        valid;
    logic        predicted_taken;
    word_t       predicted_target;
    history_t    history_before;
    logic [2:0]  tage_provider; // 0=base, 1..4=tagged tables
    logic [6:0]  tage_index;
    logic        alternate_prediction;
  } prediction_t;

  typedef struct packed {
    logic        valid;
    word_t       pc;
    word_t       instr;
    prediction_t prediction;
    exception_t  exception;
  } fetch_entry_t;

  typedef struct packed {
    logic         valid;
    word_t        pc;
    word_t        instr;
    prediction_t  prediction;

    arch_reg_t    rs1;
    arch_reg_t    rs2;
    arch_reg_t    rd;
    logic         uses_rs1;
    logic         uses_rs2;
    logic         writes_rd;

    word_t        imm;
    fu_t          fu;
    alu_op_t      alu_op;
    muldiv_op_t   md_op;
    branch_op_t   branch_op;
    operand_sel_t op_a_sel;
    operand_sel_t op_b_sel;

    logic         is_load;
    logic         is_store;
    mem_size_t    mem_size;
    logic         unsigned_load;
    system_op_t   system_op;
    exception_t   exception;
  } decoded_uop_t;

  typedef struct packed {
    decoded_uop_t dec;
    phys_reg_t    prs1;
    phys_reg_t    prs2;
    phys_reg_t    pdst;
    phys_reg_t    old_pdst; // returned to free list at commit
    logic         src1_ready;
    logic         src2_ready;
    rob_tag_t     rob_tag;
    lq_idx_t      lq_idx;
    sq_idx_t      sq_idx;
  } renamed_uop_t;

  typedef struct packed {
    logic         valid;
    renamed_uop_t uop;
    logic         src1_ready;
    logic         src2_ready;
  } issue_entry_t;

  typedef struct packed {
    logic         valid;
    renamed_uop_t uop;
    word_t        rs1_value;
    word_t        rs2_value;
  } execute_req_t;

  typedef struct packed {
    logic         valid;
    rob_tag_t     rob_tag;
    logic         writes_pdst;
    phys_reg_t    pdst;
    word_t        result;
    exception_t   exception;
    logic         is_branch;
    logic         branch_taken;
    word_t        branch_target;
    logic         mispredict;
    word_t        redirect_pc;
  } completion_t;

  typedef struct packed {
    logic         valid;
    logic         complete;
    rob_tag_t     tag;
    word_t        pc;
    word_t        instr;
    fu_t          fu;
    arch_reg_t    rd;
    logic         writes_rd;
    phys_reg_t    pdst;
    phys_reg_t    old_pdst;
    logic         is_store;
    sq_idx_t      sq_idx;
    prediction_t  prediction;
    exception_t   exception;
  } rob_entry_t;

  typedef struct packed {
    logic         valid;
    rob_tag_t     rob_tag;
    word_t        pc;
    word_t        instr;
    arch_reg_t    rd;
    logic         writes_rd;
    phys_reg_t    pdst;
    phys_reg_t    old_pdst;
    word_t        rd_value;
    logic         is_store;
    sq_idx_t      sq_idx;
    exception_t   exception;
  } commit_event_t;

  typedef struct packed {
    logic         valid;
    rob_tag_t     rob_tag;
    logic         addr_valid;
    word_t        addr;          // original byte address
    mem_size_t    size;
    logic         unsigned_load;
    logic         completed;
    phys_reg_t    pdst;
  } load_entry_t;

  typedef struct packed {
    logic         valid;
    rob_tag_t     rob_tag;
    logic         addr_valid;
    logic         data_valid;
    word_t        addr;          // original byte address
    mem_size_t    size;
    logic [3:0]   byte_mask;     // lanes of aligned 32-bit word
    word_t        data;          // shifted into selected byte lanes
    logic         committed;     // approved by ROB, not speculative
  } store_entry_t;

  typedef struct packed {
    logic         valid;
    logic         write;
    word_t        addr;          // aligned word address
    word_t        wdata;
    logic [3:0]   wstrb;
  } dmem_req_t;

  typedef struct packed {
    logic         valid;
    word_t        rdata;
    logic         error;
  } dmem_rsp_t;

  typedef struct packed {
    logic         valid;
    rob_tag_t     branch_tag;
    word_t        target_pc;
    history_t     restored_history;
  } redirect_t;

endpackage

`endif 
