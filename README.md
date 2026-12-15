# Zynq Systolic NPU (PYNQ-Z2)

An 8x8 (64-PE) INT8 systolic-array CNN accelerator targeting the AMD/Xilinx Zynq-7000 PYNQ-Z2 (`xc7z020clg400-1`) at `100 MHz`, using full-duplex AXI DMA (`MM2S` + `S2MM` over `S_AXI_HP0`) alongside AXI4-Lite control and diagnostic registers.

## Architecture

- **Compute Core ([systolic_core.v](verilog/systolic_core.v), [pe_int8.v](verilog/pe_int8.v)):** 64 signed INT8 MAC units (`DSP48E1`) arranged as an 8x8 systolic mesh with triangular input skew, diagonal control wave propagation, and staggered accumulator capture.
- **Memory Hierarchy ([act_sram.v](verilog/act_sram.v), [weight_rom_64.v](verilog/weight_rom_64.v)):**
  - Dual ping-pong 8-bank interleaved activation SRAM providing unaligned 64-bit/cycle reads and byte-masked writes.
  - 64-bit synchronous Block RAM weight ROM (`1133 x 64-bit` packed INT8 weights in [weights_64.mem](verilog/weights_64.mem)).
- **Pipeline ([npu_top.v](verilog/npu_top.v), [addr_gen.v](verilog/addr_gen.v)):**
  - `Conv1` (`28x28x1 -> 14x14x8`) and `Conv2` (`14x14x8 -> 7x7x16`) run 8 spatial pixels x 8 output channels in parallel, followed by 8-way Bias + ReLU + pipelined DSP48E1 requantization + 2x2 MaxPool.
  - `Linear` (`784 -> 10`) runs 8 features/cycle across the diagonal PEs into [argmax_10.v](verilog/argmax_10.v).
- **Host Interface ([axi4_lite_slave.v](verilog/axi4_lite_slave.v), `axi_dma_0`):**
  - `npu_top_0` AXI4-Lite slave (`0x4000_0000`, 4 KB): control, status, result, and per-PE accumulator/activity readback (`0x14`–`0x20`).
  - `axi_dma_0` (`0x4040_0000`, 64 KB): streams 784-byte images (`196 x 32-bit` beats, `TLAST` auto-start) into SRAM and streams 13-word inference packets (10 INT32 logits, predicted digit, 64-bit PE activity mask) back to DDR.

## Implementation & Resource Summary (`xc7z020clg400-1` @ `100 MHz`)

| Metric / Resource | Measured |
|---|---|
| PL Clock (`clk_fpga_0`) | `100.000 MHz` (`10.000 ns`) |
| Post-Route Timing | `WNS = +0.324 ns`, `TNS = 0.000 ns`, `WHS = +0.008 ns` |
| Methodology DRC | `0` violations |
| DSP48E1 (`npu_top_0`) | `80 / 220` (`64` PEs + `16` requantizers) |
| Full System LUTs / FFs | `9,307 / 53,200` LUTs, `11,291 / 106,400` FFs (`0` latches) |
| Block RAM | `7 / 140` tiles (`4` in `npu_top_0` ROM, `3` in DMA/interconnect) |

## Repository Layout

- `verilog/` — Synthesizable RTL (`npu_top.v`, `systolic_core.v`, `pe_int8.v`, `act_sram.v`, `weight_rom_64.v`, `addr_gen.v`, `axi4_lite_slave.v`, `npu_controller.v`, `argmax_10.v`) and `weights_64.mem`.
- `testbench/` — [tb_npu_dma.v](testbench/tb_npu_dma.v), [tb_npu_top_test.v](testbench/tb_npu_top_test.v), and unit testbenches.
- `test_vectors/` — Quantized MNIST test images, bias hex vectors, and layer config.
- `test_images/` — Sample PNG digits (`digit_0.png`–`digit_9.png`) for PYNQ-Z2 testing.
- `constraints/` — [pynq_z2.xdc](constraints/pynq_z2.xdc).
- `pynqz2/` — Exported [npu.bit](pynqz2/npu.bit), [npu.hwh](pynqz2/npu.hwh), DMA runner [pynqz2.py](pynqz2/pynqz2.py), and Vivado timing/utilization reports.
- `build_bitstream.tcl`, `pack_weights.py`, `verify_npu.py` — Vivado build, weight packer, and `xsim` golden verification scripts.

## Quick Start

### 1. Golden RTL Simulation (`xsim`)
```powershell
python pack_weights.py
python verify_npu.py --hex test_vectors\test_image_0.hex
```
Verified on `test_image_0.hex` (`7`), `test_image_1.hex` (`2`), and `test_image_2.hex` (`1`) with `0` Pool1/Pool2/logit mismatches, `tlast=1`, `stall=1`, and `pe_mask=0xffffffff_ffffffff` (`123.0 us` end-to-end sim time at `100 MHz`).

### 2. Vivado Rebuild (`2025.2`)
```powershell
vivado -mode batch -source build_bitstream.tcl
```

### 3. PYNQ-Z2 Execution
Copy `pynqz2/npu.bit`, `pynqz2/npu.hwh`, `pynqz2/pynqz2.py`, and test PNGs from `test_images/` (e.g. `test_images/digit_7.png`) to the PYNQ-Z2 board and run:
```bash
sudo python3 pynqz2.py
```
*(Hardware execution on a physical PYNQ-Z2 board is not yet run locally.)*
