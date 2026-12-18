module axi_apb_formal #(
    parameter int ADDR_WIDTH = 16,
    parameter int DATA_WIDTH = 32
) (
    input  logic                    aclk,
    input  logic                    aresetn,

    input  logic [ADDR_WIDTH-1:0]   awaddr,
    input  logic [2:0]              awprot,
    input  logic                    awvalid,
    output logic                    awready,

    input  logic [DATA_WIDTH-1:0]   wdata,
    input  logic [DATA_WIDTH/8-1:0] wstrb,
    input  logic                    wvalid,
    output logic                    wready,

    output logic [1:0]              bresp,
    output logic                    bvalid,
    input  logic                    bready,

    input  logic [ADDR_WIDTH-1:0]   araddr,
    input  logic [2:0]              arprot,
    input  logic                    arvalid,
    output logic                    arready,

    output logic [DATA_WIDTH-1:0]   rdata,
    output logic [1:0]              rresp,
    output logic                    rvalid,
    input  logic                    rready,

    output logic [ADDR_WIDTH-1:0]   paddr,
    output logic [2:0]              pprot,
    output logic                    psel,
    output logic                    penable,
    output logic                    pwrite,
    output logic [DATA_WIDTH-1:0]   pwdata,
    output logic [DATA_WIDTH/8-1:0] pstrb,
    input  logic                    pready,
    input  logic [DATA_WIDTH-1:0]   prdata,
    input  logic                    pslverr
);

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

    // Explicit past-cycle registers keep assertions clean across Yosys and Icarus
    logic                    f_past_valid = 1'b0;
    logic                    past_aresetn;

    logic                    past_awvalid;
    logic                    past_awready;
    logic [ADDR_WIDTH-1:0]   past_awaddr;
    logic [2:0]              past_awprot;

    logic                    past_wvalid;
    logic                    past_wready;
    logic [DATA_WIDTH-1:0]   past_wdata;
    logic [DATA_WIDTH/8-1:0] past_wstrb;

    logic                    past_arvalid;
    logic                    past_arready;
    logic [ADDR_WIDTH-1:0]   past_araddr;
    logic [2:0]              past_arprot;

    logic                    past_bvalid;
    logic                    past_bready;
    logic [1:0]              past_bresp;

    logic                    past_rvalid;
    logic                    past_rready;
    logic [DATA_WIDTH-1:0]   past_rdata;
    logic [1:0]              past_rresp;

    logic                    past_psel;
    logic                    past_penable;
    logic                    past_pwrite;
    logic [ADDR_WIDTH-1:0]   past_paddr;
    logic [2:0]              past_pprot;
    logic [DATA_WIDTH-1:0]   past_pwdata;
    logic [DATA_WIDTH/8-1:0] past_pstrb;
    logic                    past_pready;
    logic [DATA_WIDTH-1:0]   past_prdata;
    logic                    past_pslverr;

    always @(posedge aclk) begin
        f_past_valid     <= 1'b1;
        past_aresetn     <= aresetn;

        past_awvalid     <= awvalid;
        past_awready     <= awready;
        past_awaddr      <= awaddr;
        past_awprot      <= awprot;

        past_wvalid      <= wvalid;
        past_wready      <= wready;
        past_wdata       <= wdata;
        past_wstrb       <= wstrb;

        past_arvalid     <= arvalid;
        past_arready     <= arready;
        past_araddr      <= araddr;
        past_arprot      <= arprot;

        past_bvalid      <= bvalid;
        past_bready      <= bready;
        past_bresp       <= bresp;

        past_rvalid      <= rvalid;
        past_rready      <= rready;
        past_rdata       <= rdata;
        past_rresp       <= rresp;

        past_psel        <= psel;
        past_penable     <= penable;
        past_pwrite      <= pwrite;
        past_paddr       <= paddr;
        past_pprot       <= pprot;
        past_pwdata      <= pwdata;
        past_pstrb       <= pstrb;
        past_pready      <= pready;
        past_prdata      <= prdata;
        past_pslverr     <= pslverr;
    end

    // Start cycle 0 in reset so k-induction base state matches hardware reset
    always @(*) begin
        if (!f_past_valid) begin
            assume (!aresetn);
        end
    end

    always @(posedge aclk) begin
        if (f_past_valid && !aresetn) begin
            // Hold reset check clean
            assert (!psel && !penable && !bvalid && !rvalid);
        end

        if (f_past_valid && !past_aresetn) begin
            assert (!psel && !penable && !bvalid && !rvalid && !arready);
        end

        if (f_past_valid && past_aresetn && aresetn) begin
            // AXI4-Lite master assumptions: valid and payload stay stable until ready
            if (past_awvalid && !past_awready) begin
                assume (awvalid);
                assume (awaddr == past_awaddr);
                assume (awprot == past_awprot);
            end
            if (past_wvalid && !past_wready) begin
                assume (wvalid);
                assume (wdata == past_wdata);
                assume (wstrb == past_wstrb);
            end
            if (past_arvalid && !past_arready) begin
                assume (arvalid);
                assume (araddr == past_araddr);
                assume (arprot == past_arprot);
            end

            // AXI4-Lite slave response persistence
            if (past_bvalid && !past_bready) begin
                assert (bvalid);
                assert (bresp == past_bresp);
            end
            if (past_rvalid && !past_rready) begin
                assert (rvalid);
                assert (rdata == past_rdata);
                assert (rresp == past_rresp);
            end

            // APB4 two-phase protocol and payload stability
            if (psel && !past_psel) begin
                assert (!penable);
            end
            if (past_psel && !past_penable) begin
                assert (psel && penable);
                assert (paddr  == past_paddr);
                assert (pwrite == past_pwrite);
                assert (pwdata == past_pwdata);
                assert (pstrb  == past_pstrb);
                assert (pprot  == past_pprot);
            end
            if (past_psel && past_penable && !past_pready) begin
                assert (psel && penable);
                assert (paddr  == past_paddr);
                assert (pwrite == past_pwrite);
                assert (pwdata == past_pwdata);
                assert (pstrb  == past_pstrb);
                assert (pprot  == past_pprot);
            end
            if (past_psel && past_penable && past_pready) begin
                assert (!psel && !penable);
                if (past_pwrite) begin
                    assert (bvalid);
                    assert (bresp == (past_pslverr ? 2'b10 : 2'b00));
                end else begin
                    assert (rvalid);
                    assert (rdata == past_prdata);
                    assert (rresp == (past_pslverr ? 2'b10 : 2'b00));
                end
            end
        end

        if (aresetn) begin
            // Combinational / single-cycle protocol invariants
            if (penable) begin
                assert (psel);
            end
            if (psel && !pwrite) begin
                assert (pstrb == 4'b0000);
            end
            if (bvalid) begin
                assert (bresp == 2'b00 || bresp == 2'b10);
            end
            if (rvalid) begin
                assert (rresp == 2'b00 || rresp == 2'b10);
            end
        end

        // Cover points for stalled reads, read completions, and error propagation
        if (f_past_valid && past_aresetn && aresetn) begin
            cover (past_psel && past_penable && !past_pready && !past_pwrite);
            cover (rvalid && rready && rresp == 2'b00);
            cover (bvalid && bready && bresp == 2'b10);
            cover (rvalid && rready && rresp == 2'b10);
        end
    end

endmodule
