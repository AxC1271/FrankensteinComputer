module issue_queue
    import core_pkg::*;
(
    input  logic          clk,
    input  logic          rst_n,

    input  logic [1:0]    dispatch_valid,
    input  renamed_uop_t  dispatch_uop [2],
    output logic [1:0]    dispatch_ready,
    output logic [1:0]    dispatch_fire,

    input  completion_t   wakeup [2],

    output logic [1:0]    issue_valid,
    output issue_entry_t  issue_entry [2],
    input  logic [1:0]    issue_take,

    input  logic          flush_all,
    input  logic          squash_valid,
    input  logic [ROB_W:0] squash_count,
    input  rob_entry_t    squash_entry [ROB_DEPTH],

    output logic [$clog2(IQ_DEPTH+1)-1:0] count,
    output logic          full,
    output logic          empty
);

    localparam int CW = $clog2(IQ_DEPTH+1);

    issue_entry_t entries [IQ_DEPTH];
    logic [63:0] ages [IQ_DEPTH];
    logic [63:0] age_next;
    logic [IQ_DEPTH-1:0] killed;
    logic [IQ_DEPTH-1:0] src1_now;
    logic [IQ_DEPTH-1:0] src2_now;
    iq_idx_t issue_index [2];
    iq_idx_t dispatch_index [2];
    logic [1:0] dispatch_slot_valid;
    logic [1:0] dispatch_src1_ready;
    logic [1:0] dispatch_src2_ready;

    assign full = (count == IQ_DEPTH);
    assign empty = (count == 0);

    always_comb begin
        for (int k = 0; k < IQ_DEPTH; k++) begin
            killed[k] = 1'b0;
            if (squash_valid && entries[k].valid) begin
                for (int j = 0; j < ROB_DEPTH; j++) begin
                    if (j < int'(squash_count) && squash_entry[j].valid &&
                        entries[k].uop.rob_tag == squash_entry[j].tag)
                        killed[k] = 1'b1;
                end
            end

            src1_now[k] = entries[k].src1_ready || !entries[k].uop.dec.uses_rs1;
            src2_now[k] = entries[k].src2_ready || !entries[k].uop.dec.uses_rs2;
            for (int w = 0; w < 2; w++) begin
                if (wakeup[w].valid && wakeup[w].writes_pdst &&
                    !wakeup[w].exception.valid && wakeup[w].pdst != P0) begin
                    if (entries[k].uop.dec.uses_rs1 &&
                        entries[k].uop.prs1 == wakeup[w].pdst)
                        src1_now[k] = 1'b1;
                    if (entries[k].uop.dec.uses_rs2 &&
                        entries[k].uop.prs2 == wakeup[w].pdst)
                        src2_now[k] = 1'b1;
                end
            end
        end
    end

    always_comb begin
        logic [IQ_DEPTH-1:0] chosen;
        logic found;
        logic [63:0] best_age;
        iq_idx_t best_index;

        chosen = '0;
        issue_valid = '0;
        for (int lane = 0; lane < 2; lane++) begin
            issue_entry[lane] = '0;
            issue_index[lane] = '0;
        end

        if (rst_n && !flush_all && !squash_valid) begin
            for (int lane = 0; lane < 2; lane++) begin
                found = 1'b0;
                best_age = '1;
                best_index = '0;
                for (int k = 0; k < IQ_DEPTH; k++) begin
                    if (entries[k].valid && !killed[k] && !chosen[k] &&
                        src1_now[k] && src2_now[k] &&
                        (!found || ages[k] < best_age)) begin
                        found = 1'b1;
                        best_age = ages[k];
                        best_index = iq_idx_t'(k);
                    end
                end
                if (found) begin
                    chosen[best_index] = 1'b1;
                    issue_valid[lane] = 1'b1;
                    issue_index[lane] = best_index;
                    issue_entry[lane] = entries[best_index];
                    issue_entry[lane].src1_ready = src1_now[best_index];
                    issue_entry[lane].src2_ready = src2_now[best_index];
                    issue_entry[lane].uop.src1_ready = src1_now[best_index];
                    issue_entry[lane].uop.src2_ready = src2_now[best_index];
                end
            end
        end
    end

    always_comb begin
        int found_slots;
        found_slots = 0;
        dispatch_slot_valid = '0;
        dispatch_ready = '0;
        dispatch_fire = '0;
        for (int lane = 0; lane < 2; lane++) begin
            dispatch_index[lane] = '0;
            dispatch_src1_ready[lane] = dispatch_uop[lane].src1_ready ||
                                        !dispatch_uop[lane].dec.uses_rs1;
            dispatch_src2_ready[lane] = dispatch_uop[lane].src2_ready ||
                                        !dispatch_uop[lane].dec.uses_rs2;
            for (int w = 0; w < 2; w++) begin
                if (wakeup[w].valid && wakeup[w].writes_pdst &&
                    !wakeup[w].exception.valid && wakeup[w].pdst != P0) begin
                    if (dispatch_uop[lane].dec.uses_rs1 &&
                        dispatch_uop[lane].prs1 == wakeup[w].pdst)
                        dispatch_src1_ready[lane] = 1'b1;
                    if (dispatch_uop[lane].dec.uses_rs2 &&
                        dispatch_uop[lane].prs2 == wakeup[w].pdst)
                        dispatch_src2_ready[lane] = 1'b1;
                end
            end
        end

        for (int k = 0; k < IQ_DEPTH; k++) begin
            if (!entries[k].valid && found_slots < 2) begin
                dispatch_slot_valid[found_slots] = 1'b1;
                dispatch_index[found_slots] = iq_idx_t'(k);
                found_slots++;
            end
        end

        if (rst_n && !flush_all && !squash_valid) begin
            dispatch_ready[0] = dispatch_slot_valid[0];
            dispatch_ready[1] = dispatch_slot_valid[1] && dispatch_valid[0];
            dispatch_fire[0] = dispatch_valid[0] && dispatch_ready[0];
            dispatch_fire[1] = dispatch_valid[1] && dispatch_ready[1] &&
                               dispatch_fire[0];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= '0;
            age_next <= '0;
            for (int k = 0; k < IQ_DEPTH; k++) begin
                entries[k] <= '0;
                ages[k] <= '0;
            end
        end else if (flush_all) begin
            count <= '0;
            for (int k = 0; k < IQ_DEPTH; k++)
                entries[k] <= '0;
        end else if (squash_valid) begin
            int removed;
            removed = 0;
            for (int k = 0; k < IQ_DEPTH; k++) begin
                if (entries[k].valid && killed[k]) begin
                    entries[k] <= '0;
                    removed++;
                end else if (entries[k].valid) begin
                    entries[k].src1_ready <= src1_now[k];
                    entries[k].src2_ready <= src2_now[k];
                end
            end
            count <= count - CW'(removed);
        end else begin
            for (int k = 0; k < IQ_DEPTH; k++) begin
                if (entries[k].valid) begin
                    entries[k].src1_ready <= src1_now[k];
                    entries[k].src2_ready <= src2_now[k];
                end
            end

            for (int lane = 0; lane < 2; lane++) begin
                if (issue_valid[lane] && issue_take[lane])
                    entries[issue_index[lane]] <= '0;
            end

            for (int lane = 0; lane < 2; lane++) begin
                if (dispatch_fire[lane]) begin
                    entries[dispatch_index[lane]].valid <= 1'b1;
                    entries[dispatch_index[lane]].uop <= dispatch_uop[lane];
                    entries[dispatch_index[lane]].src1_ready <= dispatch_src1_ready[lane];
                    entries[dispatch_index[lane]].src2_ready <= dispatch_src2_ready[lane];
                    ages[dispatch_index[lane]] <= age_next + 64'(lane);
                end
            end

            age_next <= age_next + 64'(int'(dispatch_fire[0]) + int'(dispatch_fire[1]));
            count <= count + CW'(int'(dispatch_fire[0]) + int'(dispatch_fire[1]))
                           - CW'(int'(issue_valid[0] && issue_take[0]) +
                                 int'(issue_valid[1] && issue_take[1]));
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (rst_n) begin
            assert (!(dispatch_valid[1] && !dispatch_valid[0]))
                else $fatal(1, "issue_queue: unordered dispatch valid");
            assert (!(dispatch_fire[1] && !dispatch_fire[0]))
                else $fatal(1, "issue_queue: lane 1 dispatched without lane 0");
            assert (!(issue_take[0] && !issue_valid[0]))
                else $fatal(1, "issue_queue: invalid issue lane 0 acceptance");
            assert (!(issue_take[1] && !issue_valid[1]))
                else $fatal(1, "issue_queue: invalid issue lane 1 acceptance");
            assert (count <= IQ_DEPTH)
                else $fatal(1, "issue_queue: count overflow");
            if (dispatch_fire[0] && dispatch_fire[1])
                assert (dispatch_uop[0].rob_tag != dispatch_uop[1].rob_tag)
                    else $fatal(1, "issue_queue: duplicate ROB tag");
        end
    end
`endif
endmodule
