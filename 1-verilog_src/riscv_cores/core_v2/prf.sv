module prf
    import core_pkg::*;
(
    input  logic             clk,
    input  logic             rst_n,

    input  phys_reg_t        read_addr [4],
    output word_t            read_data [4],
    output logic [3:0]       read_ready,

    input  logic [1:0]       alloc_fire,
    input  phys_reg_t        alloc_pdst [2],

    input  logic [1:0]       wb_valid,
    input  phys_reg_t        wb_pdst [2],
    input  word_t            wb_data [2]
);
    word_t registers [0:PHYS_REGS-1];
    logic [PHYS_REGS-1:0] ready_bitmap;

    always_comb begin
        for (int r = 0; r < 4; r++) begin
            read_data[r]  = '0;
            read_ready[r] = 1'b0;

            if (read_addr[r] == P0) begin
                read_ready[r] = 1'b1;
            end else begin
                read_ready[r] = ready_bitmap[read_addr[r]];
                if (ready_bitmap[read_addr[r]])
                    read_data[r] = registers[read_addr[r]];

                if (wb_valid[1] && wb_pdst[1] == read_addr[r]) begin
                    read_data[r]  = wb_data[1];
                    read_ready[r] = 1'b1;
                end
                if (wb_valid[0] && wb_pdst[0] == read_addr[r]) begin
                    read_data[r]  = wb_data[0];
                    read_ready[r] = 1'b1;
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int p = 0; p < PHYS_REGS; p++) begin
                registers[p] <= '0;
                ready_bitmap[p] <= (p < ARCH_REGS);
            end
        end else begin
            for (int w = 0; w < 2; w++) begin
                if (wb_valid[w] && wb_pdst[w] != P0) begin
                    registers[wb_pdst[w]] <= wb_data[w];
                    ready_bitmap[wb_pdst[w]] <= 1'b1;
                end
            end
            for (int a = 0; a < 2; a++) begin
                if (alloc_fire[a] && alloc_pdst[a] != P0)
                    ready_bitmap[alloc_pdst[a]] <= 1'b0;
            end

            ready_bitmap[0] <= 1'b1;
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (ready_bitmap[0])
                else $fatal(1, "prf: P0 must always be ready");
            for (int a = 0; a < 2; a++) begin
                if (alloc_fire[a]) begin
                    assert (alloc_pdst[a] != P0)
                        else $fatal(1, "prf: tried to allocate P0");
                    for (int w = 0; w < 2; w++) begin
                        assert (!(wb_valid[w] && alloc_pdst[a] == wb_pdst[w]))
                            else $fatal(1, "prf: allocation/writeback tag collision");
                    end
                end
            end
            for (int w = 0; w < 2; w++) begin
                if (wb_valid[w])
                    assert (wb_pdst[w] != P0)
                        else $fatal(1, "prf: tried to write P0");
            end
            if (&alloc_fire)
                assert (alloc_pdst[0] != alloc_pdst[1])
                    else $fatal(1, "prf: duplicate allocation tags");
            if (&wb_valid)
                assert (wb_pdst[0] != wb_pdst[1])
                    else $fatal(1, "prf: duplicate writeback tags");
        end
    end
`endif
endmodule
