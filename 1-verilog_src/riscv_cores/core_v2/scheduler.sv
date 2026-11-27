module scheduler
    import core_pkg::*;
(
    input  logic         rst_n,
    input  logic         stall,
    input  logic         flush_all,
    input  logic         squash_valid,

    input  logic [1:0]   issue_valid,
    input  issue_entry_t issue_entry [2],
    output logic [1:0]   issue_take,

    input  logic         alu0_ready,
    input  logic         alu1_ready,
    input  logic         branch_ready,
    input  logic         lsu_ready,
    input  logic         muldiv_ready,
    input  logic         system_ready,

    output logic [1:0]   exec_valid,
    output issue_entry_t exec_entry [2],
    output logic [2:0]   exec_port [2]
);

    localparam logic [2:0] PORT_NONE   = 3'd0;
    localparam logic [2:0] PORT_ALU0   = 3'd1;
    localparam logic [2:0] PORT_ALU1   = 3'd2;
    localparam logic [2:0] PORT_BRANCH = 3'd3;
    localparam logic [2:0] PORT_LSU    = 3'd4;
    localparam logic [2:0] PORT_MULDIV = 3'd5;
    localparam logic [2:0] PORT_SYSTEM = 3'd6;

    always_comb begin
        logic alu0_used;
        logic alu1_used;
        logic branch_used;
        logic lsu_used;
        logic muldiv_used;
        logic system_used;
        logic can_issue;
        logic [2:0] selected_port;

        alu0_used   = 1'b0;
        alu1_used   = 1'b0;
        branch_used = 1'b0;
        lsu_used    = 1'b0;
        muldiv_used = 1'b0;
        system_used = 1'b0;
        issue_take  = '0;
        exec_valid  = '0;

        for (int lane = 0; lane < 2; lane++) begin
            exec_entry[lane] = '0;
            exec_port[lane]  = PORT_NONE;
        end

        if (rst_n && !stall && !flush_all && !squash_valid) begin
            for (int lane = 0; lane < 2; lane++) begin
                can_issue = 1'b0;
                selected_port = PORT_NONE;

                if (issue_valid[lane] && issue_entry[lane].valid &&
                    issue_entry[lane].uop.dec.valid &&
                    (issue_entry[lane].src1_ready ||
                     !issue_entry[lane].uop.dec.uses_rs1) &&
                    (issue_entry[lane].src2_ready ||
                     !issue_entry[lane].uop.dec.uses_rs2)) begin
                    case (issue_entry[lane].uop.dec.fu)
                        FU_ALU: begin
                            if (alu0_ready && !alu0_used) begin
                                selected_port = PORT_ALU0;
                                alu0_used = 1'b1;
                                can_issue = 1'b1;
                            end else if (alu1_ready && !alu1_used) begin
                                selected_port = PORT_ALU1;
                                alu1_used = 1'b1;
                                can_issue = 1'b1;
                            end
                        end
                        FU_BRANCH: begin
                            if (branch_ready && !branch_used) begin
                                selected_port = PORT_BRANCH;
                                branch_used = 1'b1;
                                can_issue = 1'b1;
                            end
                        end
                        FU_LSU: begin
                            if (lsu_ready && !lsu_used) begin
                                selected_port = PORT_LSU;
                                lsu_used = 1'b1;
                                can_issue = 1'b1;
                            end
                        end
                        FU_MULDIV: begin
                            if (muldiv_ready && !muldiv_used) begin
                                selected_port = PORT_MULDIV;
                                muldiv_used = 1'b1;
                                can_issue = 1'b1;
                            end
                        end
                        FU_SYSTEM: begin
                            if (system_ready && !system_used) begin
                                selected_port = PORT_SYSTEM;
                                system_used = 1'b1;
                                can_issue = 1'b1;
                            end
                        end
                        default: begin
                        end
                    endcase
                end

                if (can_issue) begin
                    issue_take[lane] = 1'b1;
                    exec_valid[lane] = 1'b1;
                    exec_entry[lane] = issue_entry[lane];
                    exec_port[lane] = selected_port;
                end
            end
        end
    end

`ifndef SYNTHESIS
    always_comb begin
        if (rst_n) begin
            assert ((issue_take & ~issue_valid) == 2'b00)
                else $error("scheduler: accepted an invalid candidate");
            assert (issue_take == exec_valid)
                else $error("scheduler: issue and execution handshakes disagree");
            if (exec_valid[0] && exec_valid[1]) begin
                assert (exec_port[0] != exec_port[1])
                    else $error("scheduler: duplicate execution port");
            end
        end
    end
`endif
endmodule
