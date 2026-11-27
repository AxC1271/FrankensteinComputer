`timescale 1ns / 1ps

module tb_corev1;
    localparam integer CLK_PERIOD = 10;
    localparam integer IMEM_WORDS = 1024;    // 4 KiB
    localparam integer DMEM_WORDS = 16384;   // 64 KiB

    logic clk = 0;
    logic rst_n = 0;
    logic cpu_enable = 0;

    wire [31:0] imem_addr;
    wire imem_req;
    logic [31:0] imem_rdata1, imem_rdata2;
    wire imem_ready;

    wire [31:0] dmem_addr, dmem_wdata;
    wire [3:0] dmem_wstrb;
    wire dmem_rd_en, dmem_wr_en;
    logic [31:0] dmem_rdata;
    wire dmem_ready;

    wire [31:0] debug_pc, debug_instr, debug_reg_data;
    wire debug_halted;

    core_riscv_ss dut (
        .clk(clk), .rst_n(rst_n), .cpu_enable(cpu_enable),
        .imem_addr(imem_addr), .imem_req(imem_req),
        .imem_rdata1(imem_rdata1), .imem_rdata2(imem_rdata2),
        .imem_ready(imem_ready),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
        .dmem_wstrb(dmem_wstrb),
        .dmem_rd_en(dmem_rd_en), .dmem_wr_en(dmem_wr_en),
        .dmem_rdata(dmem_rdata), .dmem_ready(dmem_ready),
        .debug_pc(debug_pc), .debug_instr(debug_instr),
        .debug_reg_data(debug_reg_data), .debug_halted(debug_halted)
    );

    always #(CLK_PERIOD/2) clk = ~clk;

    logic [31:0] imem [0:IMEM_WORDS-1];
    logic [31:0] dmem [0:DMEM_WORDS-1];
    string imem_path, dmem_path;
    logic [31:0] result_addr, expected;
    integer mem_latency, imem_count, dmem_count;
    integer max_cycles;
    logic halted_seen;

    initial begin
        if (!$value$plusargs("imem=%s", imem_path)) imem_path = "program_imem.hex";
        if (!$value$plusargs("dmem=%s", dmem_path)) dmem_path = "program_dmem.hex";
        if (!$value$plusargs("result_addr=%h", result_addr)) result_addr = 32'h00001000;
        if (!$value$plusargs("expected=%h", expected)) expected = 32'h0000002d; // 45
        if (!$value$plusargs("lat=%d", mem_latency)) mem_latency = 1;
        if (!$value$plusargs("max_cycles=%d", max_cycles)) max_cycles = 60000;
        if (mem_latency < 1) $fatal(1, "lat must be >= 1");

        for (int i=0; i<IMEM_WORDS; i++) imem[i] = 32'h00000013;
        for (int i=0; i<DMEM_WORDS; i++) dmem[i] = 32'h00000000;
        $display("Loading instruction image: %s", imem_path);
        $readmemh(imem_path, imem);
        $display("Loading data image: %s", dmem_path);
        $readmemh(dmem_path, dmem);
    end

    // Two adjacent instruction words, indexed by byte PC.
    // Model intentionally mirrors the original testbench's combinational ROM.
    always_comb begin
        if (imem_addr[1:0] != 2'b00 || (imem_addr >> 2) >= IMEM_WORDS)
            imem_rdata1 = 32'h00000013;
        else
            imem_rdata1 = imem[imem_addr >> 2];

        if (imem_addr[1:0] != 2'b00 || ((imem_addr >> 2) + 1) >= IMEM_WORDS)
            imem_rdata2 = 32'h00000013;
        else
            imem_rdata2 = imem[(imem_addr >> 2) + 1];
    end

    assign imem_ready = imem_req && (imem_count == mem_latency-1);
    assign dmem_ready = (dmem_rd_en || dmem_wr_en) &&
                        (dmem_count == mem_latency-1);
    assign dmem_rdata = (dmem_addr < 32'h00010000) ? dmem[dmem_addr >> 2] : 32'b0;

    initial begin
        imem_count = 0;
        dmem_count = 0;
        halted_seen = 0;
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            imem_count <= 0;
            dmem_count <= 0;
            halted_seen <= 0;
        end else begin
            if (!imem_req || imem_ready) imem_count <= 0;
            else imem_count <= imem_count+1;
            if (!(dmem_rd_en || dmem_wr_en) || dmem_ready) dmem_count <= 0;
            else dmem_count <= dmem_count+1;

            if (dmem_wr_en && dmem_ready) begin
                if (dmem_addr >= 32'h00010000)
                    $fatal(1, "Store outside RAM: %08h", dmem_addr);
                if (dmem_wstrb[0]) dmem[dmem_addr >> 2][7:0] <= dmem_wdata[7:0];
                if (dmem_wstrb[1]) dmem[dmem_addr >> 2][15:8] <= dmem_wdata[15:8];
                if (dmem_wstrb[2]) dmem[dmem_addr >> 2][23:16] <= dmem_wdata[23:16];
                if (dmem_wstrb[3]) dmem[dmem_addr >> 2][31:24] <= dmem_wdata[31:24];
            end
            if (cpu_enable && debug_halted) halted_seen <= 1;
        end
    end

    initial begin : run_test
        repeat (5) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);
        cpu_enable = 1;
        for (int cycle=0; cycle<max_cycles; cycle++) begin
            @(negedge clk);
            if (halted_seen) begin
                cpu_enable = 0;
                if (result_addr[1:0] != 2'b00 || result_addr >= 32'h00010000)
                    $fatal(1, "Invalid result address %08h", result_addr);
                $display("HALT after %0d cycles. RAM[%08h] = %08h (expected %08h)",
                    cycle, result_addr, dmem[result_addr >> 2], expected);
                if (dmem[result_addr >> 2] !== expected)
                    $fatal(1, "FAIL: GCC program result mismatch");
                $display("PASS: GCC-generated RV32I code executed successfully");
                $finish;
            end
        end
        $fatal(1, "TIMEOUT: no EBREAK after %0d cycles; PC=%08h", max_cycles, debug_pc);
    end
endmodule
