module systolic_array # (
    parameter int N      = 3,
    parameter int DATA_W = 32
)(
    input  logic clk,
    input  logic rst_n,

    input  logic [N*DATA_W-1:0] a_row,
    input  logic [N*DATA_W-1:0] b_col,

    input  logic valid_in,
    input  logic acc_clr_in,

    output logic [N*N*DATA_W-1:0] res,
    output logic done
);

    logic signed [DATA_W-1:0] acc_grid [0:N-1][0:N-1];
    logic acc_clr_grid [0:N-1][0:N-1];
    logic valid_grid   [0:N-1][0:N-1];
    logic pe_last_valid_d;

    logic signed [DATA_W-1:0] a_wire [0:N-1][0:N];
    logic signed [DATA_W-1:0] b_wire [0:N][0:N-1];

    genvar i, r, c;
    generate
        for (i = 0; i < N; i++) begin : gen_boundary
            assign a_wire[i][0] = a_row[i*DATA_W +: DATA_W];
            assign b_wire[0][i] = b_col[i*DATA_W +: DATA_W];
        end

        for (r = 0; r < N; r++) begin : gen_row
            for (c = 0; c < N; c++) begin : gen_col
                logic pe_acc_clr_in;
                logic pe_valid_in;

                if (r == 0 && c == 0) begin
                    assign pe_acc_clr_in = acc_clr_in;
                    assign pe_valid_in   = valid_in;
                end else if (r == 0) begin
                    assign pe_acc_clr_in = acc_clr_grid[0][c-1];
                    assign pe_valid_in   = valid_grid[0][c-1];
                end else if (c == 0) begin
                    assign pe_acc_clr_in = acc_clr_grid[r-1][0];
                    assign pe_valid_in   = valid_grid[r-1][0];
                end else begin
                    assign pe_acc_clr_in = acc_clr_grid[r-1][c] && acc_clr_grid[r][c-1];
                    assign pe_valid_in   = valid_grid[r-1][c]   && valid_grid[r][c-1];
                end

                assign res[(r*N+c)*DATA_W +: DATA_W] = acc_grid[r][c];

                pe u_pe (
                    .clk        (clk),
                    .rst_n      (rst_n),
                    .acc_clr_in (pe_acc_clr_in),
                    .acc_clr_out(acc_clr_grid[r][c]),
                    .a_in       (a_wire[r][c]),
                    .b_in       (b_wire[r][c]),
                    .a_out      (a_wire[r][c+1]),
                    .b_out      (b_wire[r+1][c]),
                    .valid_in   (pe_valid_in),
                    .valid_out  (valid_grid[r][c]),
                    .acc_out    (acc_grid[r][c])
                );
            end
        end
    endgenerate

    always_ff @(posedge clk) begin
        if (!rst_n)
            pe_last_valid_d <= 1'b0;
        else
            pe_last_valid_d <= valid_grid[N-1][N-1];
    end

    assign done = pe_last_valid_d && !valid_grid[N-1][N-1];

endmodule