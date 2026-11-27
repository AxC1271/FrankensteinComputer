module free_list
    import core_pkg::*;
(
    input  logic                     clk,
    input  logic                     rst_n,

    input  logic [1:0]               alloc_req,
    output logic [1:0]               alloc_grant,
    output phys_reg_t                alloc_pdst [2],
    input  logic [1:0]               alloc_fire,

    input  logic [1:0]               commit_free_valid,
    input  phys_reg_t                commit_free_pdst [2],
    input  logic [1:0]               squash_free_valid,
    input  phys_reg_t                squash_free_pdst [2],

    input  logic                     full_restore,
    input  logic [PHYS_REGS-1:0]     restore_live_mask,

    output logic [$clog2(PHYS_REGS+1)-1:0] free_count
);

    localparam int unsigned COUNT_W = $clog2(PHYS_REGS+1);

    logic [PHYS_REGS-1:0] free_bitmap;
    logic [PHYS_REGS-1:0] next_free_bitmap;
    logic recovery_active;

    assign recovery_active = full_restore || (|squash_free_valid);

    always_comb begin
        logic [PHYS_REGS-1:0] candidates;
        candidates = free_bitmap;
        candidates[0] = 1'b0;
        alloc_grant = '0;
        alloc_pdst[0] = P0;
        alloc_pdst[1] = P0;

        if (!recovery_active) begin
            for (int lane = 0; lane < 2; lane++) begin
                if (alloc_req[lane]) begin
                    for (int p = 1; p < PHYS_REGS; p++) begin
                        if (!alloc_grant[lane] && candidates[p]) begin
                            alloc_grant[lane] = 1'b1;
                            alloc_pdst[lane] = phys_reg_t'(p);
                            candidates[p] = 1'b0;
                        end
                    end
                end
            end
        end
    end

    always_comb begin
        next_free_bitmap = free_bitmap;

        for (int lane = 0; lane < 2; lane++) begin
            if (commit_free_valid[lane] && (commit_free_pdst[lane] != P0))
                next_free_bitmap[commit_free_pdst[lane]] = 1'b1;
            if (squash_free_valid[lane] && (squash_free_pdst[lane] != P0))
                next_free_bitmap[squash_free_pdst[lane]] = 1'b1;
        end

        if (!recovery_active) begin
            for (int lane = 0; lane < 2; lane++) begin
                if (alloc_fire[lane] && alloc_grant[lane])
                    next_free_bitmap[alloc_pdst[lane]] = 1'b0;
            end
        end

        if (full_restore)
            next_free_bitmap = ~restore_live_mask;
        next_free_bitmap[0] = 1'b0;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int p = 0; p < PHYS_REGS; p++)
                free_bitmap[p] <= (p >= ARCH_REGS);
        end else begin
            free_bitmap <= next_free_bitmap;
        end
    end

    always_comb begin
        free_count = '0;
        for (int p = 1; p < PHYS_REGS; p++)
            free_count = free_count + COUNT_W'(free_bitmap[p]);
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (!free_bitmap[0])
                else $fatal(1, "free_list: P0 must never be free");
            assert (!(|alloc_fire) || !recovery_active)
                else $fatal(1, "free_list: allocation during recovery");
            assert (!(full_restore && (|squash_free_valid)))
                else $fatal(1, "free_list: full and selective recovery overlap");
            if (full_restore)
                assert (restore_live_mask[0])
                    else $fatal(1, "free_list: restore mask must include P0");
            for (int lane = 0; lane < 2; lane++) begin
                if (alloc_fire[lane]) begin
                    assert (alloc_req[lane] && alloc_grant[lane])
                        else $fatal(1, "free_list: allocation without grant");
                    assert (alloc_pdst[lane] != P0)
                        else $fatal(1, "free_list: allocated P0");
                end
                if (commit_free_valid[lane]) begin
                    assert (commit_free_pdst[lane] != P0)
                        else $fatal(1, "free_list: tried to free P0 at commit");
                    if (!full_restore)
                        assert (!free_bitmap[commit_free_pdst[lane]])
                            else $fatal(1, "free_list: commit double free");
                end
                if (squash_free_valid[lane]) begin
                    assert (squash_free_pdst[lane] != P0)
                        else $fatal(1, "free_list: tried to free P0 at squash");
                    if (!full_restore)
                        assert (!free_bitmap[squash_free_pdst[lane]])
                            else $fatal(1, "free_list: squash double free");
                end
            end
            if (commit_free_valid == 2'b11)
                assert (commit_free_pdst[0] != commit_free_pdst[1])
                    else $fatal(1, "free_list: duplicate commit frees");
            if (squash_free_valid == 2'b11)
                assert (squash_free_pdst[0] != squash_free_pdst[1])
                    else $fatal(1, "free_list: duplicate squash frees");
            for (int a = 0; a < 2; a++)
                for (int b = 0; b < 2; b++)
                    if (commit_free_valid[a] && squash_free_valid[b])
                        assert (commit_free_pdst[a] != squash_free_pdst[b])
                            else $fatal(1, "free_list: duplicate free across ports");
        end
    end
`endif
endmodule
