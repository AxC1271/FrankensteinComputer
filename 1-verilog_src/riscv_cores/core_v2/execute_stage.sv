module execute_stage
    import core_pkg::*;
(
    input  logic         rst_n,
    input  logic         stall,
    input  logic         flush_all,
    input  logic         squash_valid,

    input  logic [1:0]   exec_valid,
    input  execute_req_t exec_req [2],
    input  logic [2:0]   exec_port [2],

    output logic         alu0_ready,
    output logic         alu1_ready,
    output logic         branch_ready,
    output logic         lsu_ready,
    output logic         muldiv_ready,
    output logic         system_ready,

    output completion_t  fast_completion [2],
    input  logic [1:0]   fast_completion_ready,

    output logic         lsu_req_valid,
    output execute_req_t lsu_req,
    input  logic         lsu_req_ready,

    output logic         muldiv_req_valid,
    output execute_req_t muldiv_req,
    input  logic         muldiv_req_ready
);
    localparam logic [2:0] PORT_NONE   = 3'd0;
    localparam logic [2:0] PORT_ALU0   = 3'd1;
    localparam logic [2:0] PORT_ALU1   = 3'd2;
    localparam logic [2:0] PORT_BRANCH = 3'd3;
    localparam logic [2:0] PORT_LSU    = 3'd4;
    localparam logic [2:0] PORT_MULDIV = 3'd5;
    localparam logic [2:0] PORT_SYSTEM = 3'd6;

    logic enabled;
    logic fast_capacity;
    word_t alu_a [2];
    word_t alu_b [2];
    alu_op_t alu_op [2];
    word_t alu_result [2];

    assign enabled = rst_n && !stall && !flush_all && !squash_valid;
    assign fast_capacity = &fast_completion_ready;
    assign alu0_ready = enabled && fast_capacity;
    assign alu1_ready = enabled && fast_capacity;
    assign branch_ready = enabled && fast_capacity;
    assign system_ready = enabled && fast_capacity;
    assign lsu_ready = enabled && lsu_req_ready;
    assign muldiv_ready = enabled && muldiv_req_ready;

    alu u_alu0 (
        .a          (alu_a[0]),
        .b          (alu_b[0]),
        .alu_opcode (alu_op[0]),
        .result     (alu_result[0])
    );

    alu u_alu1 (
        .a          (alu_a[1]),
        .b          (alu_b[1]),
        .alu_opcode (alu_op[1]),
        .result     (alu_result[1])
    );

    always_comb begin
        for (int lane = 0; lane < 2; lane++) begin
            alu_a[lane] = '0;
            alu_b[lane] = '0;
            alu_op[lane] = ALU_ADD;
            case (exec_req[lane].uop.dec.op_a_sel)
                SRC_REG:  alu_a[lane] = exec_req[lane].rs1_value;
                SRC_IMM:  alu_a[lane] = exec_req[lane].uop.dec.imm;
                SRC_PC:   alu_a[lane] = exec_req[lane].uop.dec.pc;
                SRC_ZERO: alu_a[lane] = '0;
                default:  alu_a[lane] = '0;
            endcase
            case (exec_req[lane].uop.dec.op_b_sel)
                SRC_REG:  alu_b[lane] = exec_req[lane].rs2_value;
                SRC_IMM:  alu_b[lane] = exec_req[lane].uop.dec.imm;
                SRC_PC:   alu_b[lane] = exec_req[lane].uop.dec.pc;
                SRC_ZERO: alu_b[lane] = '0;
                default:  alu_b[lane] = '0;
            endcase
            alu_op[lane] = exec_req[lane].uop.dec.alu_op;
        end
    end

    always_comb begin
        logic taken;
        logic predicted_taken;
        word_t target;
        word_t next_pc;
        word_t fallthrough;
        branch_op_t branch_op;

        lsu_req_valid = 1'b0;
        lsu_req = '0;
        muldiv_req_valid = 1'b0;
        muldiv_req = '0;
        for (int lane = 0; lane < 2; lane++)
            fast_completion[lane] = '0;

        for (int lane = 0; lane < 2; lane++) begin
            taken = 1'b0;
            target = '0;
            next_pc = '0;
            fallthrough = exec_req[lane].uop.dec.pc + 32'd4;
            predicted_taken = exec_req[lane].uop.dec.prediction.valid &&
                              exec_req[lane].uop.dec.prediction.predicted_taken;
            branch_op = exec_req[lane].uop.dec.branch_op;

            if (enabled && exec_valid[lane] && exec_req[lane].valid &&
                exec_req[lane].uop.dec.valid) begin
                case (exec_port[lane])
                    PORT_ALU0, PORT_ALU1: begin
                        if (fast_completion_ready[lane]) begin
                            fast_completion[lane].valid = 1'b1;
                            fast_completion[lane].result = alu_result[lane];
                        end
                    end
                    PORT_BRANCH: begin
                        case (branch_op)
                            BR_EQ:   taken = exec_req[lane].rs1_value == exec_req[lane].rs2_value;
                            BR_NE:   taken = exec_req[lane].rs1_value != exec_req[lane].rs2_value;
                            BR_LT:   taken = $signed(exec_req[lane].rs1_value) < $signed(exec_req[lane].rs2_value);
                            BR_GE:   taken = $signed(exec_req[lane].rs1_value) >= $signed(exec_req[lane].rs2_value);
                            BR_LTU:  taken = exec_req[lane].rs1_value < exec_req[lane].rs2_value;
                            BR_GEU:  taken = exec_req[lane].rs1_value >= exec_req[lane].rs2_value;
                            BR_JAL:  taken = 1'b1;
                            BR_JALR: taken = 1'b1;
                            default: taken = 1'b0;
                        endcase
                        target = exec_req[lane].uop.dec.pc + exec_req[lane].uop.dec.imm;
                        if (branch_op == BR_JALR)
                            target = (exec_req[lane].rs1_value + exec_req[lane].uop.dec.imm) & 32'hffff_fffe;
                        next_pc = taken ? target : fallthrough;
                        if (fast_completion_ready[lane]) begin
                            fast_completion[lane].valid = 1'b1;
                            fast_completion[lane].result = fallthrough;
                            fast_completion[lane].is_branch = 1'b1;
                            fast_completion[lane].branch_taken = taken;
                            fast_completion[lane].branch_target = next_pc;
                            if (taken && (target[1:0] != 2'b00)) begin
                                fast_completion[lane].exception.valid = 1'b1;
                                fast_completion[lane].exception.cause = EXC_INST_MISALIGNED;
                                fast_completion[lane].exception.tval = target;
                            end else begin
                                fast_completion[lane].mispredict = (predicted_taken != taken) ||
                                    (taken && exec_req[lane].uop.dec.prediction.predicted_target != target);
                                fast_completion[lane].redirect_pc = next_pc;
                            end
                        end
                    end
                    PORT_SYSTEM: begin
                        if (fast_completion_ready[lane]) begin
                            fast_completion[lane].valid = 1'b1;
                            if (exec_req[lane].uop.dec.system_op == SYS_ECALL) begin
                                fast_completion[lane].exception.valid = 1'b1;
                                fast_completion[lane].exception.cause = EXC_ECALL_M;
                                fast_completion[lane].exception.tval = '0;
                            end else if (exec_req[lane].uop.dec.system_op == SYS_EBREAK) begin
                                fast_completion[lane].exception.valid = 1'b1;
                                fast_completion[lane].exception.cause = EXC_BREAKPOINT;
                                fast_completion[lane].exception.tval = exec_req[lane].uop.dec.pc;
                            end
                        end
                    end
                    PORT_LSU: begin
                        lsu_req_valid = 1'b1;
                        lsu_req = exec_req[lane];
                        lsu_req.valid = 1'b1;
                    end
                    PORT_MULDIV: begin
                        muldiv_req_valid = 1'b1;
                        muldiv_req = exec_req[lane];
                        muldiv_req.valid = 1'b1;
                    end
                    default: begin
                    end
                endcase

                if (fast_completion[lane].valid) begin
                    fast_completion[lane].rob_tag = exec_req[lane].uop.rob_tag;
                    fast_completion[lane].pdst = exec_req[lane].uop.pdst;
                    fast_completion[lane].writes_pdst = exec_req[lane].uop.dec.writes_rd &&
                        exec_req[lane].uop.dec.rd != X0;
                    if (exec_req[lane].uop.dec.exception.valid)
                        fast_completion[lane].exception = exec_req[lane].uop.dec.exception;
                    if (fast_completion[lane].exception.valid)
                        fast_completion[lane].writes_pdst = 1'b0;
                end
            end
        end
    end

`ifndef SYNTHESIS
    always_comb begin
        if (enabled) begin
            for (int lane = 0; lane < 2; lane++) begin
                if (exec_valid[lane]) begin
                    assert (exec_req[lane].valid)
                        else $error("execute_stage: invalid execution request");
                    if (exec_port[lane] == PORT_ALU0 || exec_port[lane] == PORT_ALU1 ||
                        exec_port[lane] == PORT_BRANCH || exec_port[lane] == PORT_SYSTEM)
                        assert (fast_completion_ready[lane])
                            else $error("execute_stage: fast completion without capacity");
                    if (exec_port[lane] == PORT_LSU)
                        assert (lsu_req_ready)
                            else $error("execute_stage: LSU request not accepted");
                    if (exec_port[lane] == PORT_MULDIV)
                        assert (muldiv_req_ready)
                            else $error("execute_stage: MUL/DIV request not accepted");
                end
            end
        end
    end
`endif
endmodule
