# AXI4-Lite JTAG Master Controller

The project provides SystemVerilog modules that implement JTAG interface control via the AXI4-Lite bus. It features a pipelined architecture with independent FIFOs for commands, transmit data (`TDI`/`TMS`), and receive data (`TDO`), enabling burst-like command queuing without CPU polling overhead per transaction.

---

## Key Features

* **AXI4-Lite Slave Interface:** Memory-mapped control, status, command, and data registers.
* **Pipelined Execution:** Built-in synchronous AXI-Stream FIFOs (`cmdfifo`, `txfifo`, `rxfifo`) allow queuing multiple JTAG operations back-to-back.
* **Configurable TCK Frequency:** Programmable clock divider (`scaler`) for adapting JTAG bus speed ($f_{TCK} = \frac{f_{aclk}}{2 \cdot (\text{scaler} + 1)}$).
* **Flexible Command Set:**
  * `TDI`: Shift out data on `TDI` (`TMS` held low).
  * `TMS`: Shift out data on `TMS` (`TDI` held low).
  * `TMS_TDI`: Simultaneous interleaved shifting on both `TMS` and `TDI`.
  * `CLOCK`: Generate a specified number of `TCK` cycles with static `TDI`/`TMS` levels.
  * `SET_TDI_TMS`: Direct pin state control without toggling `TCK`.
* **Interrupt Support:** Generates a single-cycle `irq` pulse upon command completion.
* **Self-Checking Testbench:** Constrained-random verification environment with an active JTAG slave driver, scoreboard, and Vivado `xsim` Makefile flow.

---

## Architecture Overview

```text
                       +-----------------------------------------------------------------------------+

                       |                                axi_jtag_mst                                 |
                       |                                                                             |
                       |  +-------------------+               +-----------------------------------+  |
                       |  |                   |   axis_cmd    | +---------------+                 |  |
                       |  |                   |==============>| | cmdfifo       |----+            |  |
                       |  |                   |               | +---------------+    |            |  |
                       |  |                   |               |                      v            |  |
                       |  |   axi_jtag_ctrl   | axis_tdi_tms  | +---------------+  +-----------+  |  |     JTAG Bus
  AXI4-Lite Bus        |  |                   |==============>| | txfifo        |=>|  JTAG     |==+=====> tck
  ====================>|  |  (Register Map,   |               | +---------------+  |  FSM &    |==+=====> tms
  (s_axi)              |  |   Reset Gen &     |               |                    |  Shifters |==+=====> tdi

                       |  |   IRQ Logic)      |   axis_tdo    | +---------------+  |           |<=+===== tdo
  Interrupt            |  |                   |<==============| | rxfifo        |<=+-----------+  |  |
  <--------------------|  |                   |               | +---------------+                 |  |
  (irq)                |  +-------------------+               |             jtag_mst              |  |

                       |                                      +-----------------------------------+  |
                       +-----------------------------------------------------------------------------+
```

---

## Repository Structure

```text
├── rtl/
│   ├── axi/
│   │   └── axi4lite.sv          # AXI4-Lite interface & slave decoder
│   ├── axistream/
│   │   ├── axistream.sv         # AXI4-Stream interface definition
│   │   └── axistream_fifo.sv    # Synchronous FWFT-like FIFO with BRAM output stage
│   ├── generic/
│   │   └── syncram_2p.sv        # Simple dual-port synchronous RAM
│   └── jtagmst/
│       ├── jtag_mst.sv          # Core JTAG FSM, shift registers, and FIFOs
│       ├── axi_jtag_ctrl.sv     # Register map, reset generator, and IRQ logic
│       └── axi_jtag_mst.sv      # Top-level wrapper integrating controller and core
├── driver_src/
│   ├── periphslv.h              # Base periph register access wrapper
│   ├── jtag.h                   # C++ JTAG controller driver header
│   └── jtag.cpp                 # C++ JTAG controller driver implementation
├── sim_env/
│   ├── Makefile                 # Vivado xvlog/xelab/xsim build & simulation scripts
│   └── wave.tcl                 # Waveform setup script for xsim GUI
└── testbench/
    └── jtag_ctrl_tb.sv          # Constrained-random self-checking testbench
```

---

## Register Map

### Summary Table

| Offset | Name | Access | Description |
| :--- | :--- | :--- | :--- |
| `0x000` | `C_CTRL_REG` | R/W | Control register (clock divider, core enable, soft reset) |
| `0x004` | `C_STAT_REG` | RO | Status register (FIFO flags, transfer state, live `TDO`) |
| `0x008` | `C_CMD_REG` | R/W | Command descriptor register (pushes to `cmdfifo`) |
| `0x100` | `C_DATA_REG` | R/W | **Write:** Push 32-bit word to `txfifo` (`TDI`/`TMS`)<br>**Read:** Pop 32-bit word from `rxfifo` (`TDO`) |

---

### Bitfield Structures

#### 1. `C_CTRL_REG` (`0x000`, R/W)

```text
 31                         9   8         2      1        0
+-----------------------------+-------------+--------+--------+

|          Reserved           |   scaler    | enable | reset  |
+-----------------------------+-------------+--------+--------+
```

* `[0]` **`reset`**: Active-high synchronous soft reset (triggers an 8-cycle reset pulse for the JTAG core and FIFOs).
* `[1]` **`enable`**: Core enable (`1` = active, `0` = paused).
* `[8:2]` **`scaler`**: `TCK` clock divider value (default `10`).

#### 2. `C_STAT_REG` (`0x004`, RO)

```text
 31                   6      5          4          3        2          1            0
+-----------------------+-----------+----------+----------+------+-------------+-----------+

|       Reserved        | cmd_ready | tx_ready | transmit | done | instant_tdo | tdo_valid |
+-----------------------+-----------+----------+----------+------+-------------+-----------+
```

* `[0]` **`tdo_valid`**: `1` when `rxfifo` contains at least one unread 32-bit `TDO` word.
* `[1]` **`instant_tdo`**: Live state of the physical `TDO` input pin.
* `[2]` **`done`**: `1` when the last command has completed and the FSM is in `IDLE`.
* `[3]` **`transmit`**: `1` while a JTAG transfer is actively running.
* `[4]` **`tx_ready`**: `1` when `txfifo` has free space available for writing.
* `[5]` **`cmd_ready`**: `1` when `cmdfifo` has free space available for queuing a new command.

#### 3. `C_CMD_REG` (`0x008`, R/W)

```text
 31               20    19     18     16   15             2      1         0
+--------------------+--------+---------+------------------+---------+---------+

|      Reserved      | en_tdo |   cmd   |       size       | set_tdi | set_tms |
+--------------------+--------+---------+------------------+---------+---------+
```

* `[0]` **`set_tms`**: Static `TMS` level used during `CLOCK` and `SET_TDI_TMS` commands.
* `[1]` **`set_tdi`**: Static `TDI` level used during `CLOCK` and `SET_TDI_TMS` commands.
* `[15:2]` **`size`**: Number of `TCK` cycles **minus 1** (e.g., `size = 7` executes `8` `TCK` cycles). Ignored for `SET_TDI_TMS`.
* `[18:16]` **`cmd`**: Operation opcode:
  * `3'd0` (`TDI`): Shift `TDI` stream (`TMS = 0`).
  * `3'd1` (`TMS`): Shift `TMS` stream (`TDI = 0`).
  * `3'd2` (`TMS_TDI`): Interleaved shift (`TMS` = even bits, `TDI` = odd bits).
  * `3'd3` (`CLOCK`): Toggle `TCK` with static `set_tms` and `set_tdi`.
  * `3'd4` (`SET_TDI_TMS`): Drive `TMS = set_tms` and `TDI = set_tdi` immediately without toggling `TCK`.
* `[19]` **`en_tdo`**: Capture `TDO` samples on rising edges of `TCK` and push 32-bit words into `rxfifo`.

---

## Data Bit Ordering & Timing

* **Transmit (`TX FIFO`):** 32-bit words are shifted out **MSB-first** (`bit 31` -> `bit 0`). For `TMS_TDI`, pairs of bits are consumed per `TCK` cycle (`bit 31` -> `TMS`, `bit 30` -> `TDI`).
* **Receive (`RX FIFO`):** `TDO` is sampled on the rising edge of `TCK` and shifted right into a 32-bit register (`rx_shreg <= {tdo, rx_shreg[31:1]}`). If the total bit count is not a multiple of 32, the remaining bits in the final word are aligned to the **MSBs** (`[31 : 32 - rem]`).
---

## Programming Flow

### Hardware Sequence
1. **Initialize:** Write to `C_CTRL_REG` to configure `scaler` and assert `enable = 1` (`reset = 0`). Wait until the `reset` bit clears (8 clock cycles).
2. **Load Transmit Data:** For `TDI`, `TMS`, or `TMS_TDI` commands, poll `C_STAT_REG.tx_ready == 1` and write the required 32-bit payload words to `C_DATA_REG`.
3. **Queue Command:** Poll `C_STAT_REG.cmd_ready == 1` and write the command word (`size = N - 1`) to `C_CMD_REG`. Steps 2 and 3 can be repeated to queue multiple commands in a burst.
4. **Read Captured `TDO`:** For commands issued with `en_tdo = 1`, poll `C_STAT_REG.tdo_valid == 1` and read 32-bit words from `C_DATA_REG`.

---

## Simulation

The verification environment is built for **Xilinx Vivado Simulator (`xsim`)**. Navigate to `sim_env/` and use the provided `Makefile`:

```bash
# Run headless simulation with a random seed
make run

# Run simulation with a reproducible seed
make run SEED=42

# Launch Vivado xsim GUI with pre-configured waveform groups
make gui

# Remove build and simulation artifacts
make clean
```