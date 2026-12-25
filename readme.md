# 4x4 Systolic Matmul Accelerator (int8 -> int32)

A 4x4 weight-stationary systolic array for int8 matrix multiplication,
written in synthesizable SystemVerilog, with an FSM controller,
verified with Icarus Verilog.

Y = X @ W
  X: 4x4 int8 matrix
  W: 4x4 int8 weights (stationary in the array)
  Y: 4x4 int32 result

The datapath is the same shape Google's TPU uses at 256x256: each processing
element (PE) holds one weight, input X streams rightward, partial sums flow
downward. This is the smallest useful systolic array -- enough to be a real
data-flow machine, small enough to verify and synthesize in one session.

---

## Architecture

### Block diagram (logical)

```
X[0][0] -> [PE 0,0] -> [PE 0,1] -> [PE 0,2] -> [PE 0,3]
   |          |          |          |          |
X[1][0] -> [PE 1,0] -> [PE 1,1] -> [PE 1,2] -> [PE 1,3]
   |          |          |          |          |
X[2][0] -> [PE 2,0] -> [PE 2,1] -> [PE 2,2] -> [PE 2,3]
   |          |          |          |          |
X[3][0] -> [PE 3,0] -> [PE 3,1] -> [PE 3,2] -> [PE 3,3]
              |          |          |          |
              v          v          v          v
              Y[0]       Y[1]       Y[2]       Y[3]
```

- Each `PE[i][j]` holds weight `W[i][j]` (stationary -- loaded once per matmul)
- Inputs `X[m][0..3]` enter at the left edge, staggered by row (X[m][k] enters PE[k][0] at cycle m*4+k)
- Partial sums flow down through PE[k][j] -> PE[k+1][j]
- After the row wave, PE[3][j].ps_out holds `Y[m][j]`

### Files

| File | Description |
|---|---|
| `rtl/pe.sv` | Processing Element: one int8xint8->int32 MAC, weight register, valid pass-through |
| `rtl/systolic.sv` | 4x4 grid of PEs; diagonal valid-delay chain (`v0..v6`); X and ps interconnects |
| `rtl/npu_top.sv` | FSM controller: `start` -> LOAD_W -> 4x(ROW_FEED + ROW_DRAIN) -> `done`; X/Y register banks |

### Why systolic instead of 16 independent MACs?

- **Data reuse**: each X enters on the left and passes through 4 PEs (4 multiplies for one read). Each partial sum travels through 4 rows. Memory bandwidth per MAC drops 4x.
- **Local wiring**: PE[i][j] talks only to PE[i][j+1] and PE[i+1][j]. No global broadcast. This is what makes the array scale to 256x256 in real TPUs -- the interconnect stays local.
- **Regular timing**: every PE has the same 1-cycle latency, so the whole array is one pipeline stage deep. The critical path is inside a single PE (mul + add), not through 4 rows.

### Why int8 x int8 -> int32?

- Quantized neural network weights and activations are commonly int8 (one byte each). Inference is done in int8; scaling is applied at layer boundaries.
- Multiplier size: 8x8 -> 16 is 4x smaller than fp16 * fp16, and there is no float rounding logic.
- Accumulator: int8*int8 fits in 16 bits signed. Summing 4 of them fits in 18 bits, so an int32 accumulator never overflows even for many PE stages.
- This matches what every commercial AI accelerator ships: int8 datapath, int32 accumulate.

### FSM

```
S_IDLE      -> on start -> S_LOAD_W
S_LOAD_W    -> 1 cycle, load_w=1, 16 weights captured into PEs -> S_ROW_FEED
S_ROW_FEED  -> 4 cycles (feed_ctr 0..3):
                 feed_ctr==0: valid_in=1, x0_in = X[row][0]  (enters PE[0][0])
                 feed_ctr==1: x1_in = X[row][1]              (enters PE[1][0])
                 feed_ctr==2: x2_in = X[row][2]
                 feed_ctr==3: x3_in = X[row][3]
                 -> S_ROW_DRAIN
S_ROW_DRAIN -> 4 cycles (drain_ctr 0..3):
                 capture Y[row][drain_ctr] from bottom-row PE output
                 drain_ctr==3: if row==3 -> S_DONE else -> S_ROW_FEED (row++)
S_DONE      -> 1 cycle, done=1 -> S_IDLE
```

Total latency for a 4x4 matmul: `1 + 4*(4+4) + 1 = 34` cycles.

The `valid_delay` shift chain (`v0 = valid_in`, `v1 = v0` delayed by 1 cycle, ..., `v6` delayed 6 cycles) is
the diagonal wave: PE[i][j] needs `valid_in` delayed by `i+j` cycles, which is why PE[0][0] fires
at cycle 0, PE[3][3] at cycle 6. That matches the actual data arrival at each PE.

---

## Verification

All tests compile and run with Icarus Verilog 12 (`-g2012`).

| Testbench | Checks | What it proves |
|---|---:|---|
| `tb_pe.sv` | 6 | PE: signed int8xint8->int32, ps accumulation, `x_out`/`valid_out` pass-through, boundary values (-128, 127) |
| `tb_systolic.sv` | 16 | 4x4 grid: X flows right, ps flows down, diagonal valid wave, staggered input timing; 2x2 matmul [[1,2],[3,4]]@[[5,6],[7,8]]=[[19,22],[43,50]] placed in top-left of 4x4 |
| `tb_npu_top.sv` | 32 | FSM sequencing: start -> 34 cycles -> done; restartability (two matmuls back-to-back); identity X test (Y == W for all 16 values) |

Total: 54 individual checks passing.

---

## How to run

Requires `iverilog` and `vvp` (Icarus Verilog 12+).

```bash
cd sim

# PE unit test
iverilog -g2012 -o pe.out ../rtl/pe.sv ../tb/tb_pe.sv && vvp pe.out

# Systolic array (no FSM, direct drive)
iverilog -g2012 -o sys.out ../rtl/pe.sv ../rtl/systolic.sv ../tb/tb_systolic.sv && vvp sys.out

# Full accelerator (FSM + array)
iverilog -g2012 -o npu_top.out ../rtl/pe.sv ../rtl/systolic.sv ../rtl/npu_top.sv ../tb/tb_npu_top.sv && vvp npu_top.out
```

Expected outputs:
- `tb_pe`: 6 `PASS` lines + `PE tests complete.`
- `tb_systolic`: 16 `PASS` lines + `Systolic array tests complete.`
- `tb_npu_top`: 32 `PASS` lines (16 for test1 + 16 for test2) + `NPU top tests complete.`

---

## Repository layout

```
NPU/
├── rtl/
│   ├── pe.sv           # Processing Element (int8 MAC + weight reg)
│   ├── systolic.sv     # 4x4 array with X/ps interconnects and valid-delay chain
│   └── npu_top.sv      # FSM controller
├── tb/
│   ├── tb_pe.sv
│   ├── tb_systolic.sv
│   └── tb_npu_top.sv
├── sim/                # build artifacts (ignored)
├── .gitignore
└── README.md
```

---

## Roadmap

- [ ] Synthesis to SKY130 (Yosys + liberty) - report cells, FFs, area
- [ ] STA (OpenSTA) - the critical path is inside a single PE (mul + add), not 4 rows deep
- [ ] P&R (OpenLane 2 / sky130A) - try 10 ns (100 MHz); per-PE path is short
- [ ] DRC + LVS signoff (should be cleaner than the CPU: regular tileable placement, no regfile/dmem fanout)
- [ ] (stretch) bigger array (8x8) or multi-bank weights
- [ ] (stretch) small MLP: 4->4->4 with real weights loaded via an external interface

---

## Design notes and known limits

- **No external bus**: the array exposes 16 weights, 16 X inputs, 16 Y outputs, plus `start`/`done`.
  Connecting to a CPU or SoC requires either a memory-mapped register wrapper or a bus slave
  (AXI-Lite, Wishbone). Not in scope for this repo.
- **No weight memory**: 16 weights are 16 input wires, held in the PEs across the matmul.
  A real accelerator stores weights in local memory and streams them into the array.
- **No saturation**: the accumulator is int32 and we do not saturate -- for a 4x4 matmul
  the value can't exceed `4 * 128 * 128 = 65536`, so int32 is safe. Wider arrays would need
  saturating adders or wider accumulators.
- **Fixed 4x4**: no configurability -- 4x4 is the whole design. Scaling requires parameterizing
  the generate loop and extending the FSM.
- **No pipeline between FSM and array**: `valid_in` is combinational from the FSM state.
  In a higher-frequency design you would register FSM outputs.


## Physical design (OpenLane 2 / sky130A)

| Metric | Value |
|---|---:|
| Die area | 490,000 um^2 (0.49 mm^2) -- pad-limited, 772 pins |
| Cells (post-P&R) | 28,383 |
| Sequential | 1,247 FFs |
| Combinational | 9,832 |
| DRC | 0 errors |
| LVS | uniquely matched |
| Antenna | 5 nets / 5 pins (7525 antenna cells inserted) |
| Wirelength | (from metrics.json -- look up route__wirelength) |
| Power (vectorless) | (from power__total) |

### Timing (post-route, real wire parasitics)

Clock target: 12.0 ns (83.3 MHz)

| Corner | Setup WNS | Hold WNS |
|---|---:|---:|
| tt 25C 1.80V | **+4.87 ns** | +0.31 ns |
| ff -40C 1.95V | **+7.31 ns** | +0.11 ns |
| ss 100C 1.60V | **-1.50 ns** | +0.23 ns |

**Honest conclusion:** closes 83 MHz at typical and fast corners; slow corner misses
setup by 1.50 ns (~74 MHz floor). Register-to-register worst slack at ss is -1.26 ns
(plus I/O margin). Compare to CPU: 50 MHz typical / 31 MHz slow, DRC 0, LVS unique,
35 antenna nets. The NPU is faster, smaller in FF count, and cleaner on antenna
because the systolic array has:
  1. Short per-PE critical path (1 mul + 1 add) instead of a 30-gate EX-stage path
  2. Local PE-to-PE wiring (no regfile/dmem fanout mesh)
  3. Regular tileable layout (16 identical PEs)

### Layout

![Layout](docs/figures/layout_klayout.png)

### Reproduce

    cd pnr
    docker run --rm -it \
      -v "$HOME":"$HOME" \
      -v "$HOME/.volare":"$HOME/.volare" \
      -v "$(pwd)":/work \
      -e PDK_ROOT="$HOME/.volare" \
      -e PDK=sky130A \
      -w /work \
      ghcr.io/efabless/openlane2:2.3.10 \
      openlane config.json

`pnr/config.json` holds the final configuration (12 ns, 700x700 um die,
DIODE_INSERTION_STRATEGY 4). Raw numbers in
`pnr/runs/RUN_83MHz_typical_pass_ss_fail/final/metrics.json`.
