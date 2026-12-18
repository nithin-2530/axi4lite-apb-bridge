module axi4lite_to_apb #(
    parameter int ADDR_WIDTH = 16,
    parameter int DATA_WIDTH = 32
) (
    input  logic                    aclk,
    input  logic                    aresetn,

    // AXI4-Lite write address channel
    input  logic [ADDR_WIDTH-1:0]   awaddr,
    input  logic [2:0]              awprot,
    input  logic                    awvalid,
    output logic                    awready,

    // AXI4-Lite write data channel
    input  logic [DATA_WIDTH-1:0]   wdata,
    input  logic [DATA_WIDTH/8-1:0] wstrb,
    input  logic                    wvalid,
    output logic                    wready,

    // AXI4-Lite write response channel
    output logic [1:0]              bresp,
    output logic                    bvalid,
    input  logic                    bready,

    // AXI4-Lite read address channel
    input  logic [ADDR_WIDTH-1:0]   araddr,
    input  logic [2:0]              arprot,
    input  logic                    arvalid,
    output logic                    arready,

    // AXI4-Lite read data channel
    output logic [DATA_WIDTH-1:0]   rdata,
    output logic [1:0]              rresp,
    output logic                    rvalid,
    input  logic                    rready,

    // APB4 master interface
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

    localparam logic [1:0] ST_IDLE       = 2'd0;
    localparam logic [1:0] ST_APB_SETUP  = 2'd1;
    localparam logic [1:0] ST_APB_ACCESS = 2'd2;
    localparam logic [1:0] ST_AXI_RESP   = 2'd3;

    logic [1:0]              state;
    logic                    is_write;
    logic                    rd_grant;

    // Independent AW and W capture registers handle skewed write arrivals
    logic                    aw_captured;
    logic [ADDR_WIDTH-1:0]   awaddr_q;
    logic [2:0]              awprot_q;

    logic                    w_captured;
    logic [DATA_WIDTH-1:0]   wdata_q;
    logic [DATA_WIDTH/8-1:0] wstrb_q;

    logic                    aw_now;
    logic                    w_now;
    logic                    have_aw;
    logic                    have_w;
    logic [1:0]              apb_resp;

    // Keep READY independent of incoming VALID to avoid combinational loops
    assign awready = (state == ST_IDLE) && !aw_captured && !rd_grant;
    assign wready  = (state == ST_IDLE) && !w_captured  && !rd_grant;
    assign arready = (state == ST_IDLE) && rd_grant;

    assign aw_now  = awvalid && awready;
    assign w_now   = wvalid  && wready;
    assign have_aw = aw_captured || aw_now;
    assign have_w  = w_captured  || w_now;

    assign apb_resp = pslverr ? 2'b10 : 2'b00; // SLVERR : OKAY

    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            state       <= ST_IDLE;
            is_write    <= 1'b0;
            rd_grant    <= 1'b0;
            aw_captured <= 1'b0;
            awaddr_q    <= '0;
            awprot_q    <= 3'b000;
            w_captured  <= 1'b0;
            wdata_q     <= '0;
            wstrb_q     <= '0;
            bvalid      <= 1'b0;
            bresp       <= 2'b00;
            rvalid      <= 1'b0;
            rdata       <= '0;
            rresp       <= 2'b00;
            paddr       <= '0;
            pprot       <= 3'b000;
            psel        <= 1'b0;
            penable     <= 1'b0;
            pwrite      <= 1'b0;
            pwdata      <= '0;
            pstrb       <= '0;
        end else begin
            case (state)
                ST_IDLE: begin
                    if (rd_grant) begin
                        if (arvalid && arready) begin
                            paddr    <= araddr;
                            pprot    <= arprot;
                            pwrite   <= 1'b0;
                            is_write <= 1'b0;
                            psel     <= 1'b1;
                            rd_grant <= 1'b0;
`ifndef BUG_READ_PSTRB_LEAK
                            // APB4 requires PSTRB to be driven low during reads
                            pstrb    <= '0;
`endif
`ifdef BUG_PENABLE_EARLY
                            penable  <= 1'b1;
                            state    <= ST_APB_ACCESS;
`else
                            penable  <= 1'b0;
                            state    <= ST_APB_SETUP;
`endif
                        end else if (!arvalid) begin
                            rd_grant <= 1'b0;
                        end
                    end else if (have_aw && have_w) begin
                        paddr       <= aw_captured ? awaddr_q : awaddr;
                        pprot       <= aw_captured ? awprot_q : awprot;
                        pwdata      <= w_captured  ? wdata_q  : wdata;
                        pstrb       <= w_captured  ? wstrb_q  : wstrb;
                        pwrite      <= 1'b1;
                        is_write    <= 1'b1;
                        psel        <= 1'b1;
                        aw_captured <= 1'b0;
                        w_captured  <= 1'b0;
`ifdef BUG_PENABLE_EARLY
                        penable     <= 1'b1;
                        state       <= ST_APB_ACCESS;
`else
                        penable     <= 1'b0;
                        state       <= ST_APB_SETUP;
`endif
                    end else begin
                        if (aw_now) begin
                            aw_captured <= 1'b1;
                            awaddr_q    <= awaddr;
                            awprot_q    <= awprot;
                        end
                        if (w_now) begin
                            w_captured  <= 1'b1;
                            wdata_q     <= wdata;
                            wstrb_q     <= wstrb;
                        end
                        // Grant a waiting read only when no write channel is active
                        if (!have_aw && !have_w && arvalid) begin
                            rd_grant <= 1'b1;
                        end
                    end
                end

                ST_APB_SETUP: begin
                    penable <= 1'b1;
                    state   <= ST_APB_ACCESS;
                end

                ST_APB_ACCESS: begin
                    if (pready) begin
                        psel    <= 1'b0;
                        penable <= 1'b0;
                        if (is_write) begin
                            bvalid <= 1'b1;
                            bresp  <= apb_resp;
                        end else begin
                            rvalid <= 1'b1;
                            rdata  <= prdata;
                            rresp  <= apb_resp;
                        end
                        state <= ST_AXI_RESP;
                    end
                end

                ST_AXI_RESP: begin
                    if (is_write) begin
`ifdef BUG_BVALID_DROP
                        // Bug: drop BVALID without waiting for BREADY
                        bvalid <= 1'b0;
                        state  <= ST_IDLE;
`else
                        if (bvalid && bready) begin
                            bvalid <= 1'b0;
                            state  <= ST_IDLE;
                            // Round-robin fairness: let a pending read go next
                            if (arvalid) begin
                                rd_grant <= 1'b1;
                            end
                        end
`endif
                    end else begin
                        if (rvalid && rready) begin
                            rvalid <= 1'b0;
                            state  <= ST_IDLE;
                        end
                    end
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

`ifdef FORMAL
    logic f_past_valid_rtl = 1'b0;
    logic f_past_aresetn;
    logic f_past_aw_cap;
    logic f_past_w_cap;

    always @(posedge aclk) begin
        f_past_valid_rtl <= 1'b1;
        f_past_aresetn   <= aresetn;
        f_past_aw_cap    <= aw_captured;
        f_past_w_cap     <= w_captured;

        if (aresetn) begin
            if (state == ST_IDLE) begin
                assert (!psel && !penable && !bvalid && !rvalid);
                if (rd_grant) begin
                    assert (!aw_captured && !w_captured);
                end
            end else if (state == ST_APB_SETUP) begin
                assert (psel && !penable && !bvalid && !rvalid);
                assert (!rd_grant && !aw_captured && !w_captured);
                assert (is_write == pwrite);
            end else if (state == ST_APB_ACCESS) begin
                assert (psel && penable && !bvalid && !rvalid);
                assert (!rd_grant && !aw_captured && !w_captured);
                assert (is_write == pwrite);
            end else begin
                assert (!psel && !penable);
                assert (!rd_grant && !aw_captured && !w_captured);
                if (is_write) begin
                    assert (bvalid && !rvalid);
                end else begin
                    assert (rvalid && !bvalid);
                end
            end
        end

        if (f_past_valid_rtl && f_past_aresetn && aresetn) begin
            cover (f_past_aw_cap && !f_past_w_cap && wvalid && wready);
            cover (f_past_w_cap  && !f_past_aw_cap && awvalid && awready);
        end
    end
`endif

endmodule
