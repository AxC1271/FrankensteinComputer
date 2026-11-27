module rat
    import core_pkg::*;
(
    input  logic      clk,
    input  logic      rst_n,

    input  logic [1:0] rename_valid,
    input  arch_reg_t  rename_rs1      [2],
    input  arch_reg_t  rename_rs2      [2],
    input  logic [1:0] rename_uses_rs1,
    input  logic [1:0] rename_uses_rs2,
    input  arch_reg_t  rename_rd       [2],
    input  logic [1:0] rename_writes_rd,
    input  phys_reg_t  rename_new_pdst [2],
    output phys_reg_t  rename_prs1     [2],
    output phys_reg_t  rename_prs2     [2],
    output phys_reg_t  rename_old_pdst [2],

    input  logic [1:0] rename_fire,

    input  logic [1:0] commit_valid,
    input  arch_reg_t  commit_rd       [2],
    input  logic [1:0] commit_writes_rd,
    input  phys_reg_t  commit_pdst     [2],

    input  logic      full_restore,
    input  logic [1:0] rollback_valid,
    input  arch_reg_t  rollback_rd       [2],
    input  phys_reg_t  rollback_old_pdst [2],

    input  arch_reg_t  probe_rd,
    output phys_reg_t  probe_spec_pdst,
    output phys_reg_t  probe_committed_pdst
);

    phys_reg_t spec_map      [ARCH_REGS];
    phys_reg_t committed_map [ARCH_REGS];

    logic [1:0] ren_write;
    logic [1:0] com_write;
    logic [1:0] rb_write;

    phys_reg_t next_committed_map [ARCH_REGS];

    always_comb begin
        ren_write = '0;
        com_write = '0;
        rb_write  = '0;

        for (int unsigned l = 0; l < 2; l++) begin
            ren_write[l] = rename_valid[l] && rename_writes_rd[l]
                           && (rename_rd[l] != X0);
            com_write[l] = commit_valid[l] && commit_writes_rd[l]
                           && (commit_rd[l] != X0);
            rb_write[l]  = rollback_valid[l] && (rollback_rd[l] != X0);
        end

        rename_prs1[0] = rename_uses_rs1[0] ? spec_map[rename_rs1[0]] : P0;
        rename_prs2[0] = rename_uses_rs2[0] ? spec_map[rename_rs2[0]] : P0;
        rename_prs1[1] = rename_uses_rs1[1] ? spec_map[rename_rs1[1]] : P0;
        rename_prs2[1] = rename_uses_rs2[1] ? spec_map[rename_rs2[1]] : P0;

        if (ren_write[0]) begin
            if (rename_uses_rs1[1] && (rename_rs1[1] == rename_rd[0]))
                rename_prs1[1] = rename_new_pdst[0];
            if (rename_uses_rs2[1] && (rename_rs2[1] == rename_rd[0]))
                rename_prs2[1] = rename_new_pdst[0];
        end

        rename_old_pdst[0] = ren_write[0] ? spec_map[rename_rd[0]] : P0;
        rename_old_pdst[1] = ren_write[1] ? spec_map[rename_rd[1]] : P0;
        if (ren_write[0] && ren_write[1] && (rename_rd[0] == rename_rd[1]))
            rename_old_pdst[1] = rename_new_pdst[0];

        for (int unsigned r = 0; r < ARCH_REGS; r++) begin
            next_committed_map[r] = committed_map[r];
        end
        for (int unsigned l = 0; l < 2; l++) begin
            if (com_write[l])
                next_committed_map[commit_rd[l]] = commit_pdst[l];
        end
        next_committed_map[0] = P0;

        probe_spec_pdst      = spec_map[probe_rd];
        probe_committed_pdst = committed_map[probe_rd];
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int unsigned r = 0; r < ARCH_REGS; r++) begin
                spec_map[r]      <= PHYS_W'(r);
                committed_map[r] <= PHYS_W'(r);
            end
        end else begin
            for (int unsigned r = 0; r < ARCH_REGS; r++)
                committed_map[r] <= next_committed_map[r];

            if (full_restore) begin
                for (int unsigned r = 0; r < ARCH_REGS; r++)
                    spec_map[r] <= next_committed_map[r];
            end else if (|rollback_valid) begin
                if (rb_write[0])
                    spec_map[rollback_rd[0]] <= rollback_old_pdst[0];
                if (rb_write[1])
                    spec_map[rollback_rd[1]] <= rollback_old_pdst[1];
            end else begin
                if (rename_fire[0] && ren_write[0])
                    spec_map[rename_rd[0]] <= rename_new_pdst[0];
                if (rename_fire[1] && ren_write[1])
                    spec_map[rename_rd[1]] <= rename_new_pdst[1];
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (!(rename_fire[1] && !rename_fire[0]))
                else $fatal(1, "RAT: lane 1 renamed without lane 0");
            assert (!(commit_valid[1] && !commit_valid[0]))
                else $fatal(1, "RAT: lane 1 committed without lane 0");
            assert (!((|rename_fire) && (full_restore || (|rollback_valid))))
                else $fatal(1, "RAT: rename and recovery in same cycle");
            for (int unsigned l = 0; l < 2; l++) begin
                if (rename_fire[l] && ren_write[l]) begin
                    assert (rename_new_pdst[l] != P0)
                        else $fatal(1, "RAT: x0 physical register allocated");
                    assert (rename_new_pdst[l] >= PHYS_W'(ARCH_REGS))
                        else $fatal(1, "RAT: allocated reserved initial physical register");
                end
            end
        end
    end
`endif

endmodule
