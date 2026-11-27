module issue_stage
    import core_pkg::*;
(
    input  logic         rst_n,
    input  logic         stall,
    input  logic         flush_all,
    input  logic         squash_valid,

    input  logic [1:0]   issue_valid,
    input  issue_entry_t issue_entry [2],
    output logic [1:0]   issue_take,

    output phys_reg_t    prf_read_addr [4],
    input  word_t        prf_read_data [4],
    input  logic [3:0]   prf_read_ready,

    input  logic         alu0_ready,
    input  logic         alu1_ready,
    input  logic         branch_ready,
    input  logic         lsu_ready,
    input  logic         muldiv_ready,
    input  logic         system_ready,

    output logic [1:0]   exec_valid,
    output execute_req_t exec_req [2],
    output logic [2:0]   exec_port [2]
);
    logic [1:0] candidate_valid;
    issue_entry_t candidate_entry [2];
    logic [1:0] sched_valid;
    issue_entry_t sched_entry [2];

    always_comb begin
        candidate_valid = '0;
        for (int lane = 0; lane < 2; lane++) begin
            candidate_entry[lane] = issue_entry[lane];
            prf_read_addr[2*lane] = P0;
            prf_read_addr[2*lane+1] = P0;

            if (issue_valid[lane] && issue_entry[lane].valid &&
                issue_entry[lane].uop.dec.valid) begin
                if (issue_entry[lane].uop.dec.uses_rs1)
                    prf_read_addr[2*lane] = issue_entry[lane].uop.prs1;
                if (issue_entry[lane].uop.dec.uses_rs2)
                    prf_read_addr[2*lane+1] = issue_entry[lane].uop.prs2;

                candidate_valid[lane] =
                    (!issue_entry[lane].uop.dec.uses_rs1 || prf_read_ready[2*lane]) &&
                    (!issue_entry[lane].uop.dec.uses_rs2 || prf_read_ready[2*lane+1]);
            end

            candidate_valid[lane] = candidate_valid[lane] && issue_valid[lane];
            candidate_entry[lane].src1_ready =
                !issue_entry[lane].uop.dec.uses_rs1 || prf_read_ready[2*lane];
            candidate_entry[lane].src2_ready =
                !issue_entry[lane].uop.dec.uses_rs2 || prf_read_ready[2*lane+1];
        end
    end

    scheduler u_scheduler (
        .rst_n          (rst_n),
        .stall          (stall),
        .flush_all      (flush_all),
        .squash_valid   (squash_valid),
        .issue_valid    (candidate_valid),
        .issue_entry    (candidate_entry),
        .issue_take     (issue_take),
        .alu0_ready     (alu0_ready),
        .alu1_ready     (alu1_ready),
        .branch_ready   (branch_ready),
        .lsu_ready      (lsu_ready),
        .muldiv_ready   (muldiv_ready),
        .system_ready   (system_ready),
        .exec_valid     (sched_valid),
        .exec_entry     (sched_entry),
        .exec_port      (exec_port)
    );

    always_comb begin
        exec_valid = sched_valid;
        for (int lane = 0; lane < 2; lane++) begin
            exec_req[lane] = '0;
            if (sched_valid[lane]) begin
                exec_req[lane].valid = 1'b1;
                exec_req[lane].uop = sched_entry[lane].uop;
                exec_req[lane].rs1_value = prf_read_data[2*lane];
                exec_req[lane].rs2_value = prf_read_data[2*lane+1];
            end
        end
    end

`ifndef SYNTHESIS
    always_comb begin
        if (rst_n) begin
            assert (exec_valid == issue_take)
                else $error("issue_stage: acceptance mismatch");
            for (int lane = 0; lane < 2; lane++) begin
                if (exec_valid[lane]) begin
                    assert (!issue_entry[lane].uop.dec.uses_rs1 ||
                            prf_read_ready[2*lane])
                        else $error("issue_stage: rs1 is not ready");
                    assert (!issue_entry[lane].uop.dec.uses_rs2 ||
                            prf_read_ready[2*lane+1])
                        else $error("issue_stage: rs2 is not ready");
                end
            end
        end
    end
`endif
endmodule
