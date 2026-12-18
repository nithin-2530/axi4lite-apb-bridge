module apb_regfile_timer #(
    parameter int ADDR_WIDTH = 16,
    parameter int DATA_WIDTH = 32
) (
    input  logic                    pclk,
    input  logic                    presetn,
    input  logic [1:0]              cfg_wait_cycles,

    input  logic [ADDR_WIDTH-1:0]   paddr,
    input  logic [2:0]              pprot,
    input  logic                    psel,
    input  logic                    penable,
    input  logic                    pwrite,
    input  logic [DATA_WIDTH-1:0]   pwdata,
    input  logic [DATA_WIDTH/8-1:0] pstrb,
    output logic                    pready,
    output logic [DATA_WIDTH-1:0]   prdata,
    output logic                    pslverr
);

    // Register offsets:
    // 0x00 CTRL    (RW): [0] timer enable, [1] auto-reload
    // 0x04 RELOAD  (RW): 32-bit timer reload value
    // 0x08 COUNT   (RW): 32-bit down-counter
    // 0x0C SCRATCH0 (RW)
    // 0x10 SCRATCH1 (RW)
    // 0x14 SCRATCH2 (RW)
    // 0x18 SCRATCH3 (RW)
    // 0x1C STATUS  (RO): [0] running, [1] underflow_sticky
    logic [31:0] ctrl_reg;
    logic [31:0] reload_reg;
    logic [31:0] count_reg;
    logic [31:0] scratch_reg [0:3];
    logic        underflow_sticky;

    logic [1:0]  wait_cnt;
    logic        apb_xfer;
    logic        addr_unaligned;
    logic        addr_out_of_range;
    logic        ro_write;
    logic        access_err;

    assign addr_unaligned    = (paddr[1:0] != 2'b00);
    assign addr_out_of_range = (paddr[ADDR_WIDTH-1:5] != '0); // >= 0x0020
    assign ro_write          = pwrite && (paddr[4:2] == 3'd7); // 0x1C is RO
    assign access_err        = addr_unaligned || addr_out_of_range || ro_write;

    assign pready   = (psel && penable) ? (wait_cnt == 2'd0) : 1'b0;
    assign pslverr  = (psel && penable && pready) ? access_err : 1'b0;
    assign apb_xfer = psel && penable && pready;

    function automatic logic [31:0] apply_wstrb(
        input logic [31:0] old_val,
        input logic [31:0] new_val,
        input logic [3:0]  strb
    );
        logic [31:0] res;
        res = old_val;
        if (strb[0]) res[7:0]   = new_val[7:0];
        if (strb[1]) res[15:8]  = new_val[15:8];
        if (strb[2]) res[23:16] = new_val[23:16];
        if (strb[3]) res[31:24] = new_val[31:24];
        return res;
    endfunction

    // Keep unused pprot tied quietly for lint cleanliness
    logic unused_pprot;
    assign unused_pprot = &{1'b0, pprot};

    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            ctrl_reg         <= 32'd0;
            reload_reg       <= 32'd0;
            count_reg        <= 32'd0;
            scratch_reg[0]   <= 32'd0;
            scratch_reg[1]   <= 32'd0;
            scratch_reg[2]   <= 32'd0;
            scratch_reg[3]   <= 32'd0;
            underflow_sticky <= 1'b0;
            wait_cnt         <= 2'd0;
        end else begin
            // Wait-state counter: load during SETUP, count down in ACCESS
            if (psel && !penable) begin
                wait_cnt <= cfg_wait_cycles;
            end else if (psel && penable && (wait_cnt != 2'd0)) begin
                wait_cnt <= wait_cnt - 2'd1;
            end

            // Free-running timer countdown unless overridden by a bus write
            if (ctrl_reg[0]) begin
                if (count_reg == 32'd0) begin
                    underflow_sticky <= 1'b1;
                    if (ctrl_reg[1]) begin
                        count_reg <= reload_reg;
                    end else begin
                        ctrl_reg[0] <= 1'b0;
                    end
                end else begin
                    count_reg <= count_reg - 32'd1;
                end
            end

            // Register writes take precedence on the cycle pready asserts
            if (apb_xfer && pwrite && !access_err) begin
                case (paddr[4:2])
                    3'd0: begin
                        ctrl_reg <= apply_wstrb(ctrl_reg, pwdata, pstrb);
                        if (pstrb[0] && !pwdata[0]) begin
                            underflow_sticky <= 1'b0;
                        end
                    end
                    3'd1: reload_reg     <= apply_wstrb(reload_reg, pwdata, pstrb);
                    3'd2: begin
                        count_reg        <= apply_wstrb(count_reg, pwdata, pstrb);
                        underflow_sticky <= 1'b0;
                    end
                    3'd3: scratch_reg[0] <= apply_wstrb(scratch_reg[0], pwdata, pstrb);
                    3'd4: scratch_reg[1] <= apply_wstrb(scratch_reg[1], pwdata, pstrb);
                    3'd5: scratch_reg[2] <= apply_wstrb(scratch_reg[2], pwdata, pstrb);
                    3'd6: scratch_reg[3] <= apply_wstrb(scratch_reg[3], pwdata, pstrb);
                    default: ;
                endcase
            end
        end
    end

    always_comb begin
        prdata = 32'd0;
        if (psel && !pwrite && !addr_unaligned && !addr_out_of_range) begin
            case (paddr[4:2])
                3'd0: prdata = ctrl_reg;
                3'd1: prdata = reload_reg;
                3'd2: prdata = count_reg;
                3'd3: prdata = scratch_reg[0];
                3'd4: prdata = scratch_reg[1];
                3'd5: prdata = scratch_reg[2];
                3'd6: prdata = scratch_reg[3];
                3'd7: prdata = {30'd0, underflow_sticky, ctrl_reg[0]};
                default: prdata = 32'd0;
            endcase
        end
    end

endmodule
