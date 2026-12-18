# AXI4-Lite to APB4 Bridge (SV + Formal Verification)

A parameterized SystemVerilog bridge (`axi4lite_to_apb`) from an AXI4-Lite slave port to an APB4 master port, paired with a self-checking testbench, a SymbiYosys formal suite, and three compile-time bug-injection switches to verify that both verification setups actually catch protocol violations.

Everything runs on open-source tools (`iverilog`, `yosys`, `sby`, `yices-smt2`, `gtkwave`). I built and tested it locally on Windows using the YosysHQ OSS CAD Suite.

## Why AXI4-Lite to APB4 is trickier than it looks

On paper both buses look simple, but there are a few edge cases where naive bridges break:

1. **Skewed write channels (`AW` and `W`):** An AXI4-Lite master is allowed to send `AWVALID` cycles before `WVALID`, `WVALID` before `AWVALID`, or both together. The bridge captures each channel independently (`aw_captured`, `w_captured`) and only kicks off the APB transfer once both have arrived.
2. **No combinational `VALID -> READY` loops:** `awready`, `wready`, and `arready` depend only on the internal FSM state and capture flags—never on incoming `awvalid`/`wvalid`/`arvalid` on the same clock.
3. **Read/write contention:** Writes take priority while a partial `AW` or `W` is already sitting in the capture registers; otherwise a registered `rd_grant` bit lets waiting reads in without starving either channel (and gives a waiting `arvalid` immediate turn right after a write finishes).
4. **APB4 `PSTRB` on reads:** Section 3.1.2 of the APB4 spec requires `PSTRB` to stay `0` during reads. Forgetting to clear `pstrb` after a write is an easy bug to miss in basic directed tests.

## Repo Layout

```text
axi4lite-apb-bridge/
├── rtl/
│   ├── axi4lite_to_apb.sv     # AXI4-Lite slave -> APB4 master bridge + formal invariants
│   └── apb_regfile_timer.sv   # Test APB4 peripheral (timer, scratch regs, wait states, PSLVERR)
├── tb/
│   └── tb_axi4lite_apb.sv     # Protocol monitor, byte scoreboard, directed + 500 random txns
├── formal/
│   ├── axi_apb_formal.sv      # AXI master assumptions, protocol assertions, cover points
│   └── bridge.sby             # SymbiYosys config (prove, cover, and 3 BMC bug tasks)
├── run_regression.py          # Runs all 4 sims and 5 formal tasks
└── NOTES.md                   # FSM details, k-induction notes, and SVA equivalents for interviews
```

## Test Peripheral Register Map (`apb_regfile_timer.sv`)

Used in simulation to exercise byte strobes, programmable wait states (`cfg_wait_cycles` = 0..3), and `PSLVERR -> SLVERR` (`2'b10`) propagation:

| Offset | Name | Access | Notes |
| :--- | :--- | :--- | :--- |
| `0x00` | `CTRL` | RW | `[0]` timer enable, `[1]` auto-reload |
| `0x04` | `RELOAD` | RW | 32-bit reload value |
| `0x08` | `COUNT` | RW | 32-bit down-counter |
| `0x0C`..`0x18` | `SCRATCH0..3` | RW | 4x 32-bit scratch registers (supports `PSTRB`) |
| `0x1C` | `STATUS` | RO | `[0]` running, `[1]` sticky underflow (writes return `PSLVERR`) |
| `>= 0x20` / unaligned | — | — | Returns `PSLVERR` |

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
