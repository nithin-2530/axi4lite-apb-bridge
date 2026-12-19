# AXI4-Lite to APB4 Bridge (SV + Formal Verification)

A parameterized SystemVerilog bridge (`axi4lite_to_apb`) from an AXI4-Lite slave port to an APB4 master port, paired with a self-checking testbench, a SymbiYosys formal suite, and three compile-time bug-injection switches to verify that both verification setups actually catch protocol violations.

Everything runs on open-source tools (`iverilog`, `yosys`, `sby`, `yices-smt2`, `gtkwave`). I built and tested it locally on Windows using the YosysHQ OSS CAD Suite.

## Protocol Details Handled

- **Independent `AW` and `W` capture:** AXI4-Lite allows `AWVALID` before `WVALID`, `WVALID` before `AWVALID`, or both on the same cycle. Each channel latches independently (`aw_captured`, `w_captured`) and the APB transfer starts once both arrive.
- **Registered `READY` outputs:** `awready`, `wready`, and `arready` are driven strictly from internal FSM state and capture flags rather than incoming `VALID` signals, avoiding combinational `VALID -> READY` paths across the bus boundary.
- **Read/write arbitration:** In-progress partial writes hold priority while `aw_captured` or `w_captured` is set; otherwise a registered `rd_grant` flag grants waiting reads and gives a pending `arvalid` immediate turn after a write completes so write bursts cannot starve reads.
- **APB4 read strobes (`PSTRB`):** Drives `PSTRB = 4'b0000` on all APB read transfers as required by the AMBA APB4 specification (Section 3.1.2).

## Files

- `rtl/axi4lite_to_apb.sv` - Parameterized AXI4-Lite slave to APB4 master bridge and `FORMAL` state invariants.
- `rtl/apb_regfile_timer.sv` - APB4 timer/scratch register peripheral with configurable wait states and `PSLVERR` responses.
- `tb/tb_axi4lite_apb.sv` - Directed + randomized self-checking testbench with bus protocol checks and byte-accurate scoreboard.
- `formal/axi_apb_formal.sv` & `formal/bridge.sby` - SymbiYosys k-induction proof, cover checks, and BMC bug-hunting tasks.
- `run_regression.py` - Runs all 4 simulation targets and 5 SymbiYosys tasks.
- `NOTES.md` - FSM notes, k-induction details, and concurrent SVA equivalents.

## Test Peripheral Register Map (`apb_regfile_timer.sv`)

Used in simulation to exercise byte strobes, programmable wait states (`cfg_wait_cycles` = 0..3), and `PSLVERR -> SLVERR` (`2'b10`) propagation:

| Offset | Name | Access | Notes |
| :--- | :--- | :--- | :--- |
| `0x00` | `CTRL` | RW | `[0]` timer enable, `[1]` auto-reload |
| `0x04` | `RELOAD` | RW | 32-bit reload value |
| `0x08` | `COUNT` | RW | 32-bit down-counter |
| `0x0C`..`0x18` | `SCRATCH0..3` | RW | 4x 32-bit scratch registers (supports `PSTRB`) |
| `0x1C` | `STATUS` | RO | `[0]` running, `[1]` sticky underflow (writes return `PSLVERR`) |
| `>= 0x20` / unaligned | - | - | Returns `PSLVERR` |

## Bug-Injection & Verification Results

Running `python run_regression.py` compiles and verifies the clean RTL and then re-runs both verification flows with each bug enabled:

| Switch / Task | Injected Bug | Simulation (`iverilog`) | SymbiYosys (`yices`) |
| :--- | :--- | :--- | :--- |
| Clean RTL (`prove_clean`, `cover_clean`) | None | Pass (529 txns, 0 errors) | Pass (k-induction depth 16 + all covers) |
| `BUG_PENABLE_EARLY` | Asserts `PENABLE` on first cycle of `PSEL` (skips `SETUP`) | Caught by protocol monitor | Counterexample at step 3 |
| `BUG_BVALID_DROP` | Drops `BVALID` after 1 cycle without waiting for `BREADY` | Caught by monitor + timeout | Counterexample at step 6 |
| `BUG_READ_PSTRB_LEAK` | Leaves prior write strobe in `PSTRB` during reads | Caught by `PSTRB==0` check | Counterexample at step 7 |

Note on tool dialect: Open-source Yosys and Icarus Verilog do not support commercial concurrent SVA (`|->`, `|=>`) or constrained-random classes (`rand`). The checks here use synchronous `past_*` shadow registers and `$urandom` so everything runs natively in OSS CAD Suite without proprietary licenses. See [NOTES.md](NOTES.md) for the concurrent SVA translations.

## Running It Locally

Make sure `iverilog`, `vvp`, and `sby` are in your `PATH` (or set `OSS_CAD_SUITE` to your OSS CAD Suite folder):

```bash
python run_regression.py
```

To generate waveforms for simulation or inspect a formal counterexample trace in GTKWave:

```bash
iverilog -g2012 -DDUMP_VCD -o sim.vvp rtl/axi4lite_to_apb.sv rtl/apb_regfile_timer.sv tb/tb_axi4lite_apb.sv
vvp sim.vvp
gtkwave tb_axi4lite_apb.vcd

# Or inspect a formal counterexample trace after running sby:
gtkwave formal/bridge_bug_bvalid/engine_0/trace.vcd
```
