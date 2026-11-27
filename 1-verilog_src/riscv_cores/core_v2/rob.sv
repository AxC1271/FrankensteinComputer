module rob
    import core_pkg::*;
(
    input  logic         clk,
    input  logic         rst_n,

    input  logic [1:0]   alloc_valid,
    input  renamed_uop_t alloc_uop [2],
    output logic [1:0]   alloc_ready,
    output logic [1:0]   alloc_fire,
    output rob_tag_t     alloc_tag [2],

    input  completion_t  completion [2],

    input  logic [1:0]   retire_ready,
    input  logic         store_commit_ready,
    output logic [1:0]   retire_valid,
    output logic [1:0]   retire_fire,
    output commit_event_t retire_event [2],

    output logic         trap_valid,
    output rob_tag_t     trap_tag,
    output exception_t   trap_exception,
    output word_t        trap_pc,

    input  logic         flush_all,
    input  logic         squash_valid,
    input  rob_tag_t     squash_keep_tag,
    output logic         squash_found,
    output logic [ROB_W:0] squash_count,
    output rob_entry_t   squash_entry [ROB_DEPTH],

    output logic [ROB_W:0] count,
    output logic         empty,
    output logic         full,
    output rob_idx_t     head_idx,
    output rob_idx_t     tail_idx
);

    rob_entry_t entry [ROB_DEPTH];
    word_t result_value [ROB_DEPTH];
    logic [ROB_GEN_BITS-1:0] next_gen [ROB_DEPTH];
    logic [ROB_W:0] keep_count;
    rob_idx_t keep_tail;
    logic block_front;

    assign empty = (count == 0);
    assign full  = (count == ROB_DEPTH);
    assign block_front = flush_all || squash_valid;

    always_comb begin
        rob_idx_t index0;
        rob_idx_t index1;
        index0 = tail_idx;
        index1 = tail_idx + rob_idx_t'(1);

        alloc_tag[0] = '{idx:index0, gen:next_gen[index0]};
        alloc_tag[1] = '{idx:index1, gen:next_gen[index1]};
        alloc_ready = '0;
        alloc_fire = '0;
        if (rst_n && !block_front) begin
            alloc_ready[0] = (count < ROB_DEPTH);
            alloc_ready[1] = (count < ROB_DEPTH-1) && alloc_valid[0];
            alloc_fire[0] = alloc_valid[0] && alloc_ready[0];
            alloc_fire[1] = alloc_valid[1] && alloc_ready[1] && alloc_fire[0];
        end
    end

    always_comb begin
        rob_idx_t h0;
        rob_idx_t h1;
        h0 = head_idx;
        h1 = head_idx + rob_idx_t'(1);
        retire_event[0] = '0;
        retire_event[1] = '0;
        retire_valid = '0;
        retire_fire = '0;
        trap_valid = 1'b0;
        trap_tag = '0;
        trap_exception = '0;
        trap_pc = '0;

        if (rst_n && !block_front && count != 0 && entry[h0].valid && entry[h0].complete) begin
            if (entry[h0].exception.valid) begin
                trap_valid = 1'b1;
                trap_tag = entry[h0].tag;
                trap_exception = entry[h0].exception;
                trap_pc = entry[h0].pc;
            end else begin
                retire_valid[0] = !entry[h0].is_store || store_commit_ready;
                retire_event[0] = make_commit_event(entry[h0], result_value[h0]);
                retire_event[0].valid = retire_valid[0];
                retire_fire[0] = retire_valid[0] && retire_ready[0];
                if (retire_fire[0] && count > 1 && entry[h1].valid && entry[h1].complete &&
                    !entry[h1].exception.valid && !entry[h1].is_store) begin
                    retire_valid[1] = 1'b1;
                    retire_event[1] = make_commit_event(entry[h1], result_value[h1]);
                    retire_fire[1] = retire_ready[1];
                end
            end
        end
    end

    always_comb begin
        rob_idx_t idx;
        squash_found = 1'b0;
        keep_count = count;
        keep_tail = tail_idx;
        squash_count = '0;
        for (int k = 0; k < ROB_DEPTH; k++)
            squash_entry[k] = '0;

        for (int k = 0; k < ROB_DEPTH; k++) begin
            idx = head_idx + rob_idx_t'(k);
            if (squash_valid && k < int'(count) && entry[idx].valid &&
                entry[idx].tag == squash_keep_tag) begin
                squash_found = 1'b1;
                keep_count = (ROB_W+1)'(k + 1);
                keep_tail = idx + rob_idx_t'(1);
            end
        end
        if (squash_valid && squash_found) begin
            squash_count = count - keep_count;
            for (int k = 0; k < ROB_DEPTH; k++) begin
                if (k < int'(squash_count)) begin
                    idx = tail_idx - rob_idx_t'(k + 1);
                    squash_entry[k] = entry[idx];
                end
            end
        end
    end

    function automatic commit_event_t make_commit_event(input rob_entry_t e, input word_t value);
        commit_event_t c;
        c = '0;
        c.valid = e.valid;
        c.rob_tag = e.tag;
        c.pc = e.pc;
        c.instr = e.instr;
        c.rd = e.rd;
        c.writes_rd = e.writes_rd;
        c.pdst = e.pdst;
        c.old_pdst = e.old_pdst;
        c.rd_value = value;
        c.is_store = e.is_store;
        c.sq_idx = e.sq_idx;
        c.exception = e.exception;
        return c;
    endfunction

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= '0;
            head_idx <= '0;
            tail_idx <= '0;
            for (int k = 0; k < ROB_DEPTH; k++) begin
                entry[k] <= '0;
                result_value[k] <= '0;
                next_gen[k] <= '0;
            end
        end else if (flush_all) begin
            count <= '0;
            head_idx <= '0;
            tail_idx <= '0;
            for (int k = 0; k < ROB_DEPTH; k++)
                entry[k] <= '0;
        end else begin
            for (int lane = 0; lane < 2; lane++) begin
                rob_idx_t idx;
                idx = completion[lane].rob_tag.idx;
                if (completion[lane].valid && entry[idx].valid &&
                    entry[idx].tag == completion[lane].rob_tag &&
                    !entry[idx].complete) begin
                    entry[idx].complete <= 1'b1;
                    if (completion[lane].exception.valid)
                        entry[idx].exception <= completion[lane].exception;
                    if (completion[lane].writes_pdst)
                        result_value[idx] <= completion[lane].result;
                end
            end

            if (squash_valid) begin
                if (squash_found) begin
                    count <= keep_count;
                    tail_idx <= keep_tail;
                    for (int k = 0; k < ROB_DEPTH; k++) begin
                        if (k < int'(squash_count))
                            entry[tail_idx - rob_idx_t'(k + 1)] <= '0;
                    end
                end
            end else begin
                if (retire_fire[0])
                    entry[head_idx] <= '0;
                if (retire_fire[1])
                    entry[head_idx + rob_idx_t'(1)] <= '0;

                for (int lane = 0; lane < 2; lane++) begin
                    rob_idx_t idx;
                    if (alloc_fire[lane]) begin
                        idx = alloc_tag[lane].idx;
                        entry[idx] <= '{
                            valid:1'b1,
                            complete:1'b0,
                            tag:alloc_tag[lane],
                            pc:alloc_uop[lane].dec.pc,
                            instr:alloc_uop[lane].dec.instr,
                            fu:alloc_uop[lane].dec.fu,
                            rd:alloc_uop[lane].dec.rd,
                            writes_rd:alloc_uop[lane].dec.writes_rd && (alloc_uop[lane].dec.rd != X0),
                            pdst:alloc_uop[lane].pdst,
                            old_pdst:alloc_uop[lane].old_pdst,
                            is_store:alloc_uop[lane].dec.is_store,
                            sq_idx:alloc_uop[lane].sq_idx,
                            prediction:alloc_uop[lane].dec.prediction,
                            exception:alloc_uop[lane].dec.exception
                        };
                        result_value[idx] <= '0;
                        next_gen[idx] <= next_gen[idx] + 1'b1;
                        if (alloc_uop[lane].dec.exception.valid)
                            entry[idx].complete <= 1'b1;
                    end
                end

                head_idx <= head_idx + rob_idx_t'(int'(retire_fire[0]) + int'(retire_fire[1]));
                tail_idx <= tail_idx + rob_idx_t'(int'(alloc_fire[0]) + int'(alloc_fire[1]));
                count <= count + (ROB_W+1)'(int'(alloc_fire[0]) + int'(alloc_fire[1]))
                               - (ROB_W+1)'(int'(retire_fire[0]) + int'(retire_fire[1]));
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (!(alloc_valid[1] && !alloc_valid[0]))
                else $fatal(1, "rob: non-prefix allocation");
            assert (!(retire_ready[1] && !retire_ready[0]))
                else $fatal(1, "rob: non-prefix retirement readiness");
            assert (!(alloc_fire[1] && !alloc_fire[0]))
                else $fatal(1, "rob: lane 1 allocated without lane 0");
            assert (!(retire_fire[1] && !retire_fire[0]))
                else $fatal(1, "rob: lane 1 retired without lane 0");
            assert (count <= ROB_DEPTH)
                else $fatal(1, "rob: occupancy overflow");
            assert (!(flush_all && squash_valid))
                else $fatal(1, "rob: overlapping flush modes");
            if (squash_valid)
                assert (squash_found)
                    else $fatal(1, "rob: recovery anchor not found");
            for (int a = 0; a < 2; a++) begin
                for (int b = a+1; b < 2; b++) begin
                    if (completion[a].valid && completion[b].valid &&
                        completion[a].rob_tag == completion[b].rob_tag)
                        $fatal(1, "rob: duplicate completions for same tag");
                end
            end
        end
    end
`endif
endmodule
