`timescale 1ns/1ps

module tb_axi4lite_apb;

    localparam int ADDR_WIDTH = 16;
    localparam int DATA_WIDTH = 32;

    logic                    aclk = 1'b0;
    logic                    aresetn;
    logic [1:0]              cfg_wait_cycles;

    logic [ADDR_WIDTH-1:0]   awaddr;
    logic [2:0]              awprot;
    logic                    awvalid;
    logic                    awready;

    logic [DATA_WIDTH-1:0]   wdata;
    logic [DATA_WIDTH/8-1:0] wstrb;
    logic                    wvalid;
    logic                    wready;

    logic [1:0]              bresp;
    logic                    bvalid;
    logic                    bready;

    logic [ADDR_WIDTH-1:0]   araddr;
    logic [2:0]              arprot;
    logic                    arvalid;
    logic                    arready;

    logic [DATA_WIDTH-1:0]   rdata;
    logic [1:0]              rresp;
    logic                    rvalid;
    logic                    rready;

    logic [ADDR_WIDTH-1:0]   paddr;
    logic [2:0]              pprot;
    logic                    psel;
    logic                    penable;
    logic                    pwrite;
    logic [DATA_WIDTH-1:0]   pwdata;
    logic [DATA_WIDTH/8-1:0] pstrb;
    logic                    pready;
    logic [DATA_WIDTH-1:0]   prdata;
    logic                    pslverr;

    int protocol_errors   = 0;
    int scoreboard_errors = 0;
    int total_txns        = 0;

    // 100 MHz clock
    always #5 aclk = ~aclk;

    axi4lite_to_apb #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) dut (
        .aclk    (aclk),
        .aresetn (aresetn),
        .awaddr  (awaddr),
        .awprot  (awprot),
        .awvalid (awvalid),
        .awready (awready),
        .wdata   (wdata),
        .wstrb   (wstrb),
        .wvalid  (wvalid),
        .wready  (wready),
        .bresp   (bresp),
        .bvalid  (bvalid),
        .bready  (bready),
        .araddr  (araddr),
        .arprot  (arprot),
        .arvalid (arvalid),
        .arready (arready),
        .rdata   (rdata),
        .rresp   (rresp),
        .rvalid  (rvalid),
        .rready  (rready),
        .paddr   (paddr),
        .pprot   (pprot),
        .psel    (psel),
        .penable (penable),
        .pwrite  (pwrite),
        .pwdata  (pwdata),
        .pstrb   (pstrb),
        .pready  (pready),
        .prdata  (prdata),
        .pslverr (pslverr)
    );

    apb_regfile_timer #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) periph (
        .pclk            (aclk),
        .presetn         (aresetn),
        .cfg_wait_cycles (cfg_wait_cycles),
        .paddr           (paddr),
        .pprot           (pprot),
        .psel            (psel),
        .penable         (penable),
        .pwrite          (pwrite),
        .pwdata          (pwdata),
        .pstrb           (pstrb),
        .pready          (pready),
        .prdata          (prdata),
        .pslverr         (pslverr)
    );

    // -------------------------------------------------------------------------
    // Synchronous AXI4-Lite & APB4 protocol monitor
    // -------------------------------------------------------------------------
    logic                    m_past_valid = 1'b0;
    logic                    m_past_aresetn;
    logic                    m_past_bvalid, m_past_bready;
    logic [1:0]              m_past_bresp;
    logic                    m_past_rvalid, m_past_rready;
    logic [31:0]             m_past_rdata;
    logic [1:0]              m_past_rresp;
    logic                    m_past_psel, m_past_penable, m_past_pwrite, m_past_pready, m_past_pslverr;
    logic [ADDR_WIDTH-1:0]   m_past_paddr;
    logic [2:0]              m_past_pprot;
    logic [31:0]             m_past_pwdata, m_past_prdata;
    logic [3:0]              m_past_pstrb;

    task automatic report_proto_err(input string msg);
        begin
            protocol_errors++;
            if (protocol_errors <= 10) begin
                $display("[PROTO_ERR @ %0t] %s", $time, msg);
            end
        end
    endtask

    always @(posedge aclk) begin
        m_past_valid   <= 1'b1;
        m_past_aresetn <= aresetn;
        m_past_bvalid  <= bvalid;
        m_past_bready  <= bready;
        m_past_bresp   <= bresp;
        m_past_rvalid  <= rvalid;
        m_past_rready  <= rready;
        m_past_rdata   <= rdata;
        m_past_rresp   <= rresp;
        m_past_psel    <= psel;
        m_past_penable <= penable;
        m_past_pwrite  <= pwrite;
        m_past_paddr   <= paddr;
        m_past_pprot   <= pprot;
        m_past_pwdata  <= pwdata;
        m_past_pstrb   <= pstrb;
        m_past_pready  <= pready;
        m_past_prdata  <= prdata;
        m_past_pslverr <= pslverr;

        if (m_past_valid && m_past_aresetn && aresetn) begin
            if (m_past_bvalid && !m_past_bready && (!bvalid || (bresp !== m_past_bresp))) begin
                report_proto_err("BVALID/BRESP dropped or changed before BREADY");
            end
            if (m_past_rvalid && !m_past_rready && (!rvalid || (rdata !== m_past_rdata) || (rresp !== m_past_rresp))) begin
                report_proto_err("RVALID/RDATA/RRESP dropped or changed before RREADY");
            end
            if (psel && !m_past_psel && penable) begin
                report_proto_err("APB SETUP violated: PENABLE asserted on first cycle of PSEL");
            end
            if (m_past_psel && !m_past_penable) begin
                if (!psel || !penable || paddr !== m_past_paddr || pwrite !== m_past_pwrite ||
                    pwdata !== m_past_pwdata || pstrb !== m_past_pstrb || pprot !== m_past_pprot) begin
                    report_proto_err("APB SETUP->ACCESS transition failed or payload changed");
                end
            end
            if (m_past_psel && m_past_penable && !m_past_pready) begin
                if (!psel || !penable || paddr !== m_past_paddr || pwrite !== m_past_pwrite ||
                    pwdata !== m_past_pwdata || pstrb !== m_past_pstrb || pprot !== m_past_pprot) begin
                    report_proto_err("APB ACCESS payload mutated while PREADY low");
                end
            end
            if (m_past_psel && m_past_penable && m_past_pready && (psel || penable)) begin
                report_proto_err("PSEL/PENABLE stayed high after PREADY completed transfer");
            end
        end

        if (aresetn) begin
            if (penable && !psel) begin
                report_proto_err("PENABLE asserted without PSEL");
            end
            if (psel && !pwrite && (pstrb !== 4'b0000)) begin
                report_proto_err($sformatf("APB4 read has non-zero PSTRB = 4'b%04b", pstrb));
            end
        end
    end

    // -------------------------------------------------------------------------
    // Shadow scoreboard for RW registers (CTRL, RELOAD, SCRATCH0..3)
    // -------------------------------------------------------------------------
    logic [31:0] shadow_regs [0:6]; // 0:CTRL, 1:RELOAD, 2:COUNT, 3..6:SCRATCH0..3

    function automatic logic [31:0] mask_write(
        input logic [31:0] old_v,
        input logic [31:0] new_v,
        input logic [3:0]  strb
    );
        logic [31:0] res;
        res = old_v;
        if (strb[0]) res[7:0]   = new_v[7:0];
        if (strb[1]) res[15:8]  = new_v[15:8];
        if (strb[2]) res[23:16] = new_v[23:16];
        if (strb[3]) res[31:24] = new_v[31:24];
        return res;
    endfunction

    task automatic axi_write(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [31:0]           data,
        input logic [3:0]            strb,
        input int                    aw_delay,
        input int                    w_delay,
        input int                    bready_delay,
        input logic [1:0]            exp_resp
    );
        int cyc;
        bit aw_done, w_done, b_done;
        begin
            aw_done = 1'b0;
            w_done  = 1'b0;
            b_done  = 1'b0;
            cyc     = 0;

            @(negedge aclk);
            awaddr  = addr;
            awprot  = 3'b000;
            wdata   = data;
            wstrb   = strb;
            awvalid = (aw_delay == 0);
            wvalid  = (w_delay == 0);
            bready  = 1'b0;

            while (!b_done && cyc < 200) begin
                @(posedge aclk);
                cyc++;
                if (awvalid && awready) aw_done = 1'b1;
                if (wvalid  && wready)  w_done  = 1'b1;
                if (bvalid  && bready) begin
                    b_done = 1'b1;
                    if (bresp !== exp_resp) begin
                        scoreboard_errors++;
                        $display("[SB_ERR @ %0t] Write addr 0x%04h got bresp=%b expected=%b",
                                 $time, addr, bresp, exp_resp);
                    end
                end

                @(negedge aclk);
                if (aw_done) awvalid = 1'b0;
                else if (cyc >= aw_delay) awvalid = 1'b1;

                if (w_done) wvalid = 1'b0;
                else if (cyc >= w_delay) wvalid = 1'b1;

                if (b_done) begin
                    bready = 1'b0;
                end else if (aw_done && w_done) begin
                    if (bready_delay > 0) begin
                        bready_delay--;
                        bready = 1'b0;
                    end else begin
                        bready = 1'b1;
                    end
                end
            end

            if (!b_done) begin
                scoreboard_errors++;
                $display("[TIMEOUT @ %0t] Write transaction hung at addr 0x%04h", $time, addr);
                awvalid = 1'b0;
                wvalid  = 1'b0;
                bready  = 1'b0;
            end

            if (exp_resp == 2'b00 && addr >= 16'h0004 && addr <= 16'h0018 && addr != 16'h0008 && addr[1:0] == 2'b00) begin
                shadow_regs[addr[4:2]] = mask_write(shadow_regs[addr[4:2]], data, strb);
            end
            total_txns++;
        end
    endtask

    task automatic axi_read(
        input  logic [ADDR_WIDTH-1:0] addr,
        input  int                    rready_delay,
        input  logic [1:0]            exp_resp,
        input  bit                    check_data,
        input  logic [31:0]           exp_data,
        output logic [31:0]           got_data
    );
        int cyc;
        bit ar_done, r_done;
        begin
            ar_done  = 1'b0;
            r_done   = 1'b0;
            cyc      = 0;
            got_data = 32'd0;

            @(negedge aclk);
            araddr  = addr;
            arprot  = 3'b000;
            arvalid = 1'b1;
            rready  = 1'b0;

            while (!r_done && cyc < 200) begin
                @(posedge aclk);
                cyc++;
                if (arvalid && arready) ar_done = 1'b1;
                if (rvalid  && rready) begin
                    r_done   = 1'b1;
                    got_data = rdata;
                    if (rresp !== exp_resp) begin
                        scoreboard_errors++;
                        $display("[SB_ERR @ %0t] Read addr 0x%04h got rresp=%b expected=%b",
                                 $time, addr, rresp, exp_resp);
                    end else if (check_data && (rdata !== exp_data)) begin
                        scoreboard_errors++;
                        $display("[SB_ERR @ %0t] Read addr 0x%04h got 0x%08h expected 0x%08h",
                                 $time, addr, rdata, exp_data);
                    end
                end

                @(negedge aclk);
                if (ar_done) arvalid = 1'b0;
                if (r_done) begin
                    rready = 1'b0;
                end else if (ar_done) begin
                    if (rready_delay > 0) begin
                        rready_delay--;
                        rready = 1'b0;
                    end else begin
                        rready = 1'b1;
                    end
                end
            end

            if (!r_done) begin
                scoreboard_errors++;
                $display("[TIMEOUT @ %0t] Read transaction hung at addr 0x%04h", $time, addr);
                arvalid = 1'b0;
                rready  = 1'b0;
            end
            total_txns++;
        end
    endtask

    // Simultaneous AW + W + AR contention test
    task automatic test_concurrent_rw();
        int cyc;
        bit aw_done, w_done, b_done, ar_done, r_done;
        begin
            aw_done = 0; w_done = 0; b_done = 0; ar_done = 0; r_done = 0;
            cyc = 0;
            @(negedge aclk);
            awaddr  = 16'h000C;
            awprot  = 3'b000;
            awvalid = 1'b1;
            wdata   = 32'hCAFE_BABE;
            wstrb   = 4'hF;
            wvalid  = 1'b1;
            bready  = 1'b1;
            araddr  = 16'h0010;
            arprot  = 3'b000;
            arvalid = 1'b1;
            rready  = 1'b1;

            while ((!b_done || !r_done) && cyc < 200) begin
                @(posedge aclk);
                cyc++;
                if (awvalid && awready) aw_done = 1;
                if (wvalid  && wready)  w_done  = 1;
                if (arvalid && arready) ar_done = 1;
                if (bvalid  && bready) begin
                    b_done = 1;
                    if (bresp !== 2'b00) scoreboard_errors++;
                end
                if (rvalid  && rready) begin
                    r_done = 1;
                    if (rresp !== 2'b00 || rdata !== shadow_regs[4]) scoreboard_errors++;
                end

                @(negedge aclk);
                if (aw_done) awvalid = 1'b0;
                if (w_done)  wvalid  = 1'b0;
                if (ar_done) arvalid = 1'b0;
                if (b_done)  bready  = 1'b0;
                if (r_done)  rready  = 1'b0;
            end

            if (!b_done || !r_done) begin
                scoreboard_errors++;
                $display("[TIMEOUT @ %0t] Concurrent RW contention failed", $time);
                awvalid = 0; wvalid = 0; arvalid = 0; bready = 0; rready = 0;
            end else begin
                shadow_regs[3] = 32'hCAFE_BABE;
            end
            total_txns += 2;
        end
    endtask

    // Main test sequence
    logic [31:0] rval;
    int seed = 32'h2026_1218;
    int idx;
    logic [15:0] rand_addr;
    logic [31:0] rand_data;
    logic [3:0]  rand_strb;
    int aw_d, w_d, resp_d;

    initial begin
        `ifdef DUMP_VCD
            $dumpfile("tb_axi4lite_apb.vcd");
            $dumpvars(0, tb_axi4lite_apb);
        `endif

        aresetn         = 1'b0;
        cfg_wait_cycles = 2'd0;
        awaddr          = '0;
        awprot          = '0;
        awvalid         = 1'b0;
        wdata           = '0;
        wstrb           = '0;
        wvalid          = 1'b0;
        bready          = 1'b0;
        araddr          = '0;
        arprot          = '0;
        arvalid         = 1'b0;
        rready          = 1'b0;
        for (int k = 0; k < 7; k++) shadow_regs[k] = 32'd0;

        repeat (4) @(posedge aclk);
        @(negedge aclk);
        aresetn = 1'b1;

        // 1. Simultaneous write + readback across wait states
        for (int ws = 0; ws < 4; ws++) begin
            cfg_wait_cycles = ws[1:0];
            axi_write(16'h000C, 32'h1122_3344 + ws, 4'hF, 0, 0, 0, 2'b00);
            axi_read (16'h000C, 0, 2'b00, 1'b1, shadow_regs[3], rval);
        end

        // 2. Skewed AW-first and W-first arrivals
        cfg_wait_cycles = 2'd1;
        axi_write(16'h0010, 32'hDEAD_BEEF, 4'hF, 0, 3, 0, 2'b00);
        axi_read (16'h0010, 0, 2'b00, 1'b1, shadow_regs[4], rval);

        axi_write(16'h0014, 32'hA5A5_5A5A, 4'hF, 3, 0, 0, 2'b00);
        axi_read (16'h0014, 0, 2'b00, 1'b1, shadow_regs[5], rval);

        // 3. Partial byte-strobe writes
        axi_write(16'h0018, 32'h1234_5678, 4'b1111, 0, 0, 0, 2'b00);
        axi_write(16'h0018, 32'h0000_00AA, 4'b0001, 0, 0, 0, 2'b00);
        axi_write(16'h0018, 32'hBBCC_0000, 4'b1100, 1, 0, 0, 2'b00);
        axi_read (16'h0018, 0, 2'b00, 1'b1, shadow_regs[6], rval);

        // 4. Master backpressure (BREADY=0 and RREADY=0 stalls)
        axi_write(16'h000C, 32'h5566_7788, 4'hF, 0, 0, 4, 2'b00);
        axi_read (16'h000C, 4, 2'b00, 1'b1, shadow_regs[3], rval);

        // 5. Simultaneous AW + W + AR arbitration
        test_concurrent_rw();
        axi_read(16'h000C, 0, 2'b00, 1'b1, 32'hCAFE_BABE, rval);

        // 6. Error responses (PSLVERR -> SLVERR 2'b10)
        axi_write(16'h001C, 32'hFFFF_FFFF, 4'hF, 0, 0, 0, 2'b10); // RO STATUS
        axi_read (16'h0030, 0, 2'b10, 1'b0, 32'd0, rval);         // unmapped
        axi_write(16'h0002, 32'h1234_5678, 4'hF, 0, 0, 0, 2'b10); // unaligned

        // 7. Timer smoke test (RELOAD=20, COUNT=6, enable one-shot, wait, check STATUS)
        cfg_wait_cycles = 2'd0;
        axi_write(16'h0004, 32'd20, 4'hF, 0, 0, 0, 2'b00);
        axi_write(16'h0008, 32'd6,  4'hF, 0, 0, 0, 2'b00);
        axi_write(16'h0000, 32'd1,  4'hF, 0, 0, 0, 2'b00);
        repeat (15) @(posedge aclk);
        axi_read (16'h001C, 0, 2'b00, 1'b1, 32'h0000_0002, rval); // underflow_sticky=1, running=0
        axi_write(16'h0000, 32'd0,  4'hF, 0, 0, 0, 2'b00);

        // 8. 500-transaction seeded pseudo-random stress loop
        for (int iter = 0; iter < 500; iter++) begin
            cfg_wait_cycles = $urandom(seed) % 4;
            aw_d   = $urandom(seed) % 4;
            w_d    = $urandom(seed) % 4;
            resp_d = $urandom(seed) % 4;

            if (($urandom(seed) % 10) == 0) begin
                // 10% error-path traffic (unmapped or RO write)
                if (($urandom(seed) % 2) == 0) begin
                    axi_write(16'h001C, $urandom(seed), 4'hF, aw_d, w_d, resp_d, 2'b10);
                end else begin
                    axi_read(16'h0040 + (($urandom(seed) % 8) * 4), resp_d, 2'b10, 1'b0, 32'd0, rval);
                end
            end else begin
                // Pick RELOAD (1) or SCRATCH0..3 (3..6)
                idx = (($urandom(seed) % 5) == 0) ? 1 : (3 + ($urandom(seed) % 4));
                rand_addr = idx * 4;
                if (($urandom(seed) % 2) == 0) begin
                    rand_data = $urandom(seed);
                    rand_strb = ($urandom(seed) % 15) + 1; // 1..15
                    axi_write(rand_addr, rand_data, rand_strb, aw_d, w_d, resp_d, 2'b00);
                end else begin
                    axi_read(rand_addr, resp_d, 2'b00, 1'b1, shadow_regs[idx], rval);
                end
            end
        end

        $display("============================================================");
        $display("Simulation complete | txns=%0d | proto_err=%0d | sb_err=%0d",
                 total_txns, protocol_errors, scoreboard_errors);
        $display("============================================================");

        if (protocol_errors == 0 && scoreboard_errors == 0) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $display("RESULT: FAIL");
            $fatal(1, "Verification detected protocol or scoreboard errors");
        end
    end

endmodule
