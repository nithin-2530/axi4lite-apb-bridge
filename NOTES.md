# Design & Verification Notes

Personal notes from building the bridge and getting k-induction to close in SymbiYosys. Useful as a quick refresher before interviews.

## 1. FSM & Handshake Choices

Four states in `rtl/axi4lite_to_apb.sv`:

- `ST_IDLE`: Waits for either a full write (`AW` + `W`) or a read grant (`rd_grant`).
  - `awready = !aw_captured && !rd_grant`
  - `wready  = !w_captured && !rd_grant`
  - `arready = rd_grant`
  - Why register `rd_grant` instead of driving `arready = !awvalid && !wvalid`? Driving `READY` combinationally from `VALID` creates a timing path across the AXI boundary (and can cause combinational loops if a master also looks at `READY` to compute `VALID`). Waiting one clock to assert `rd_grant` only adds 1 cycle to an idle read and keeps all `READY` outputs purely registered-state based.
  - Round-robin touch: when a write finishes its `BVALID && BREADY` handshake in `ST_AXI_RESP`, if `arvalid` is waiting, `rd_grant` is set high immediately on transition back to `ST_IDLE` so heavy write bursts cannot starve reads.
- `ST_APB_SETUP`: Drives `psel = 1`, `penable = 0` for exactly 1 clock.
- `ST_APB_ACCESS`: Drives `penable = 1` and holds `paddr`, `pprot`, `pwrite`, `pwdata`, `pstrb` completely frozen until `pready == 1`. On `pready`, drops `psel`/`penable`, maps `pslverr` to `2'b10` (`SLVERR`) or `2'b00` (`OKAY`), and latches `bvalid` or `rvalid`/`rdata`.
- `ST_AXI_RESP`: Holds `bvalid`/`bresp` until `bready`, or `rvalid`/`rdata`/`rresp` until `rready`.

## 2. What Gotchas Showed Up During Formal Verification

1. **Hierarchical references in Yosys:** Initially I checked `dut.state` and `dut.aw_captured` from inside `axi_apb_formal.sv`. Yosys `read -formal` treated those dotted paths as implicit undriven wires and immediately failed step 2. Moving the internal FSM state invariants into `rtl/axi4lite_to_apb.sv` under `` `ifdef FORMAL `` fixed it cleanly while keeping `axi_apb_formal.sv` purely interface-level.
2. **Closing k-induction (`UNKNOWN` -> `PASS`):** Basecase BMC passed all 16 cycles right away, but temporal induction failed on `rvalid` after `psel && penable && pready && !pwrite`. In induction, the solver is allowed to invent any starting state that satisfies the current assertions—and it picked `state == ST_APB_ACCESS`, `pwrite == 0`, `is_write == 1`, because nothing tied `is_write` to `pwrite`. Adding `assert (is_write == pwrite)` in `ST_APB_SETUP` and `ST_APB_ACCESS` closed k-induction at step 14.

## 3. Translating the Synchronous Checks to Commercial SVA

Since open-source Yosys doesn't parse concurrent SVA (`|->`, `|=>`) without commercial plugins, `axi_apb_formal.sv` uses explicit `past_*` shadow registers. In Questa/VCS/Xcelium/JasperGold, the same checks look like this:

```systemverilog
// APB SETUP must last 1 cycle before ACCESS
property p_apb_setup_to_access;
    @(posedge aclk) disable iff (!aresetn)
    $rose(psel) |-> (!penable ##1 (psel && penable));
endproperty

// APB payload must stay stable while PREADY is low
property p_apb_access_stable;
    @(posedge aclk) disable iff (!aresetn)
    (psel && penable && !pready) |=>
        (psel && penable && $stable(paddr) && $stable(pwrite) &&
         $stable(pwdata) && $stable(pstrb) && $stable(pprot));
endproperty

// AXI BVALID/BRESP stability under BREADY backpressure
property p_bvalid_stable;
    @(posedge aclk) disable iff (!aresetn)
    (bvalid && !bready) |=> (bvalid && $stable(bresp));
endproperty

// APB4 read strobe must be zero
property p_apb4_read_pstrb_zero;
    @(posedge aclk) disable iff (!aresetn)
    (psel && !pwrite) |-> (pstrb == '0);
endproperty
```
