`timescale 1ns/1ps

module tb_systolic_array;

    parameter int N          = 4;
    parameter int DATA_W     = 32;
    parameter int NUM_TRIALS = 5;

    logic clk;
    logic rst_n;

    logic [N*DATA_W-1:0] a_row;
    logic [N*DATA_W-1:0] b_col;
    logic valid_in;
    logic acc_clr_in;

    logic [N*N*DATA_W-1:0] res;
    function automatic int get_res(input int r, input int c);
        logic signed [DATA_W-1:0] v;
        v = res[(r*N+c)*DATA_W +: DATA_W];
        return v;
    endfunction
    logic done;

    systolic_array #(
        .N     (N),
        .DATA_W(DATA_W)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .a_row     (a_row),
        .b_col     (b_col),
        .valid_in  (valid_in),
        .acc_clr_in(acc_clr_in),
        .res       (res),
        .done      (done)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    int A        [0:N-1][0:N-1];
    int B        [0:N-1][0:N-1];
    int expected [0:N-1][0:N-1];

    function automatic int dot_product (
        input int row,
        input int col
    );
        int sum = 0;
        for (int k = 0; k < N; k++) begin
            sum += A[row][k] * B[k][col];
        end
        return sum;
    endfunction

    task automatic compute_golden();
        for (int r = 0; r < N; r++) begin
            for (int c = 0; c < N; c++) begin
                expected[r][c] = dot_product(r, c);
            end
        end
    endtask

    task automatic randomize_matrices();
        for (int r = 0; r < N; r++) begin
            for (int c = 0; c < N; c++) begin
                A[r][c] = int'($urandom_range(20, 0)) - 10;
                B[r][c] = int'($urandom_range(20, 0)) - 10;
            end
        end
    endtask

    task automatic print_matrices(input int trial_num);
        $display("\n--- Trial %0d ---", trial_num);
        $display("Matrix A:");
        for (int r = 0; r < N; r++) begin
            $write("  [");
            for (int c = 0; c < N; c++) begin
                $write("%6d", A[r][c]);
            end
            $display(" ]");
        end

        $display("Matrix B:");
        for (int r = 0; r < N; r++) begin
            $write("  [");
            for (int c = 0; c < N; c++) begin
                $write("%6d", B[r][c]);
            end
            $display(" ]");
        end

        $display("Expected Matrix:");
        for (int r = 0; r < N; r++) begin
            $write("  [");
            for (int c = 0; c < N; c++) begin
                $write("%6d", expected[r][c]);
            end
            $display(" ]");
        end

        $display("DUT Result (res):");
        for (int r = 0; r < N; r++) begin
            $write("  [");
            for (int c = 0; c < N; c++) begin
                $write("%6d", get_res(r,c));
            end
            $display(" ]");
        end
    endtask

    initial begin
        rst_n      = 0;
        valid_in   = 0;
        acc_clr_in = 0;
        for (int i = 0; i < N; i++) begin
            a_row[i*DATA_W +: DATA_W] = 0;
            b_col[i*DATA_W +: DATA_W] = 0;
        end

        repeat (2) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        for (int trial = 0; trial < NUM_TRIALS; trial++) begin
            randomize_matrices();
            compute_golden();

            for (int t = 0; t < (2 * N - 1); t++) begin
                valid_in   <= (t < N);
                acc_clr_in <= (t == 0);

                for (int i = 0; i < N; i++) begin
                    if ((t >= i) && (t < i + N)) begin
                        a_row[i*DATA_W +: DATA_W] <= A[i][t - i];
                        b_col[i*DATA_W +: DATA_W] <= B[t - i][i];
                    end else begin
                        a_row[i*DATA_W +: DATA_W] <= 0;
                        b_col[i*DATA_W +: DATA_W] <= 0;
                    end
                end
                @(posedge clk);
            end

            for (int i = 0; i < N; i++) begin
                a_row[i*DATA_W +: DATA_W] <= 0;
                b_col[i*DATA_W +: DATA_W] <= 0;
            end

            wait (done == 1'b1);
            @(posedge clk);

            print_matrices(trial);

            for (int r = 0; r < N; r++) begin
                for (int c = 0; c < N; c++) begin
                    if (get_res(r,c) !== expected[r][c]) begin
                        $display("FAIL Trial %0d at [%0d][%0d]: got %0d, expected %0d",
                                 trial, r, c, get_res(r,c), expected[r][c]);
                        $finish;
                    end
                end
            end

            $display("PASS Trial %0d (%0dx%0d random matrices)", trial, N, N);
        end

        $display("\nALL %0d RANDOM TRIALS PASSED!", NUM_TRIALS);
        $finish;
    end

endmodule