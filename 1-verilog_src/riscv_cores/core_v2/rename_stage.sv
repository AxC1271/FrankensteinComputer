module rename_stage
    import core_pkg::*;
(
    input  logic                 clk,
    input  logic                 rst_n,

    input  logic [1:0]           in_valid,
    input  decoded_uop_t         in_uop [2],
    output logic [1:0]           in_fire,

    output logic [1:0]           out_valid,
    output renamed_uop_t         out_uop [2],
    input  logic [1:0]           out_ready,

    input  logic [1:0]           commit_valid,
    input  arch_reg_t            commit_rd [2],
    input  logic [1:0]           commit_writes_rd,
    input  phys_reg_t            commit_pdst [2],
    input  logic [1:0]           commit_free_valid,
    input  phys_reg_t            commit_free_pdst [2],

    input  logic [1:0]           wb_valid,
    input  phys_reg_t            wb_pdst [2],
    input  word_t                wb_data [2],

    input  logic                 full_restore,
    input  logic [PHYS_REGS-1:0] restore_live_mask,
    input  logic [1:0]           rollback_valid,
    input  arch_reg_t            rollback_rd [2],
    input  phys_reg_t            rollback_old_pdst [2],
    input  logic [1:0]           squash_free_valid,
    input  phys_reg_t            squash_free_pdst [2],

    output logic [$clog2(PHYS_REGS+1)-1:0] free_count,

    input  arch_reg_t            probe_rd,
    output phys_reg_t            probe_spec_pdst,
    output phys_reg_t            probe_committed_pdst
);
    logic recovery_active;
    logic [1:0] alloc_req, alloc_grant, alloc_fire;
    phys_reg_t alloc_pdst [2];
    phys_reg_t src1_tag [2], src2_tag [2], old_pdst [2];
    phys_reg_t read_addr [4];
    word_t read_data [4];
    logic [3:0] read_ready;
    logic [1:0] rename_writes;
    arch_reg_t rat_rs1 [2], rat_rs2 [2], rat_rd [2];
    logic [1:0] rat_uses_rs1, rat_uses_rs2, rat_writes_rd;

    assign recovery_active = full_restore || (|rollback_valid) || (|squash_free_valid);

    always_comb begin
        for (int lane = 0; lane < 2; lane++) begin
            rename_writes[lane] = in_valid[lane] && in_uop[lane].writes_rd &&
                                  (in_uop[lane].rd != X0);
            alloc_req[lane] = rename_writes[lane] && !recovery_active && rst_n;
            rat_rs1[lane] = in_uop[lane].rs1;
            rat_rs2[lane] = in_uop[lane].rs2;
            rat_rd[lane]  = in_uop[lane].rd;
            rat_uses_rs1[lane] = in_uop[lane].uses_rs1;
            rat_uses_rs2[lane] = in_uop[lane].uses_rs2;
            rat_writes_rd[lane] = in_uop[lane].writes_rd;
        end
    end

    free_list u_free_list (
        .clk                 (clk),
        .rst_n               (rst_n),
        .alloc_req           (alloc_req),
        .alloc_grant         (alloc_grant),
        .alloc_pdst          (alloc_pdst),
        .alloc_fire          (alloc_fire),
        .commit_free_valid   (commit_free_valid),
        .commit_free_pdst    (commit_free_pdst),
        .squash_free_valid   (squash_free_valid),
        .squash_free_pdst    (squash_free_pdst),
        .full_restore        (full_restore),
        .restore_live_mask   (restore_live_mask),
        .free_count          (free_count)
    );

    rat u_rat (
        .clk                  (clk),
        .rst_n                (rst_n),
        .rename_valid         (in_valid),
        .rename_rs1           (rat_rs1),
        .rename_rs2           (rat_rs2),
        .rename_uses_rs1      (rat_uses_rs1),
        .rename_uses_rs2      (rat_uses_rs2),
        .rename_rd            (rat_rd),
        .rename_writes_rd     (rat_writes_rd),
        .rename_new_pdst      (alloc_pdst),
        .rename_prs1          (src1_tag),
        .rename_prs2          (src2_tag),
        .rename_old_pdst      (old_pdst),
        .rename_fire          (in_fire),
        .commit_valid         (commit_valid),
        .commit_rd            (commit_rd),
        .commit_writes_rd     (commit_writes_rd),
        .commit_pdst          (commit_pdst),
        .full_restore         (full_restore),
        .rollback_valid       (rollback_valid),
        .rollback_rd          (rollback_rd),
        .rollback_old_pdst    (rollback_old_pdst),
        .probe_rd             (probe_rd),
        .probe_spec_pdst      (probe_spec_pdst),
        .probe_committed_pdst (probe_committed_pdst)
    );

    assign read_addr[0] = src1_tag[0];
    assign read_addr[1] = src2_tag[0];
    assign read_addr[2] = src1_tag[1];
    assign read_addr[3] = src2_tag[1];

    prf u_prf (
        .clk          (clk),
        .rst_n        (rst_n),
        .read_addr    (read_addr),
        .read_data    (read_data),
        .read_ready   (read_ready),
        .alloc_fire   (alloc_fire),
        .alloc_pdst   (alloc_pdst),
        .wb_valid     (wb_valid),
        .wb_pdst      (wb_pdst),
        .wb_data      (wb_data)
    );

    always_comb begin
        out_valid = '0;
        in_fire   = '0;
        alloc_fire = '0;
        for (int lane = 0; lane < 2; lane++)
            out_uop[lane] = '0;

        if (rst_n && !recovery_active) begin
            out_valid[0] = in_valid[0] && (!rename_writes[0] || alloc_grant[0]);
            out_valid[1] = out_valid[0] && in_valid[1] &&
                           (!rename_writes[1] || alloc_grant[1]);
            in_fire[0] = out_valid[0] && out_ready[0];
            in_fire[1] = out_valid[1] && out_ready[1] && in_fire[0];
        end

        for (int lane = 0; lane < 2; lane++) begin
            alloc_fire[lane] = in_fire[lane] && rename_writes[lane];
            out_uop[lane].dec      = in_uop[lane];
            out_uop[lane].prs1     = src1_tag[lane];
            out_uop[lane].prs2     = src2_tag[lane];
            out_uop[lane].pdst     = rename_writes[lane] ? alloc_pdst[lane] : P0;
            out_uop[lane].old_pdst = rename_writes[lane] ? old_pdst[lane] : P0;
            out_uop[lane].src1_ready = !in_uop[lane].uses_rs1 || read_ready[2*lane];
            out_uop[lane].src2_ready = !in_uop[lane].uses_rs2 || read_ready[2*lane+1];

            out_uop[lane].rob_tag = '0;
            out_uop[lane].lq_idx  = '0;
            out_uop[lane].sq_idx  = '0;
        end

        if (in_valid[0] && rename_writes[0] && in_valid[1] &&
            in_uop[1].uses_rs1 && in_uop[1].rs1 == in_uop[0].rd)
            out_uop[1].src1_ready = 1'b0;
        if (in_valid[0] && rename_writes[0] && in_valid[1] &&
            in_uop[1].uses_rs2 && in_uop[1].rs2 == in_uop[0].rd)
            out_uop[1].src2_ready = 1'b0;
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (!(in_valid[1] && !in_valid[0]))
                else $fatal(1, "rename_stage: input not an ordered prefix");
            assert (!(out_ready[1] && !out_ready[0]))
                else $fatal(1, "rename_stage: dispatch ready not a prefix");
            assert (!(in_fire[1] && !in_fire[0]))
                else $fatal(1, "rename_stage: lane1 accepted without lane0");
            assert (!(recovery_active && (|in_fire)))
                else $fatal(1, "rename_stage: acceptance during recovery");
            assert (!(full_restore && ((|rollback_valid) || (|squash_free_valid))))
                else $fatal(1, "rename_stage: mixed recovery modes");
        end
    end
`endif
endmodule
