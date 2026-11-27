module pe (
    input  logic clk,
    input  logic rst_n,

    input  logic acc_clr_in,
    output logic acc_clr_out,

    // tile elements, make it fixed 32-bit int for now
    input  logic signed [31:0] a_in,
    input  logic signed [31:0] b_in,

    output logic signed [31:0] a_out,
    output logic signed [31:0] b_out,

    // valid signals for more efficient reset
    input  logic valid_in,
    output logic valid_out,

    // accumulated result
    output logic signed [31:0] acc_out
);

    // internal sum for this PE
    logic signed [31:0] acc_i;
    assign acc_out = acc_i;
    
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            acc_i       <= 32'b0;
            valid_out   <= 1'b0;
            acc_clr_out <= 1'b0;
        end else begin
            a_out       <= a_in;
            b_out       <= b_in;
            valid_out   <= valid_in;
            acc_clr_out <= acc_clr_in;

            // handle accumulator logic
            if (valid_in) begin
                if (acc_clr_in) begin
                    acc_i <= a_in * b_in; // start new dot product
                end else begin 
                    acc_i <= acc_i + a_in * b_in; // accumulate
                end
            end
        end
    end

endmodule