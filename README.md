# Z80 Physical Core (z80_physical_core)

An 8-bit vintage microarchitecture and physical layout automation project implementing the Zilog Z80 register banking scheme, a 4-bit cycling ALU core, and a cross-environment GDSII/DEF physical design pipeline targeting the SkyWater 130nm PDK.

---

## 🚀 Key Architectural Details

### 1. Register Banking (RTL)
- **Dual-Bank Configuration**: Implements the main register set (`A`, `F`, `B`, `C`, `D`, `E`, `H`, `L`) and shadow register set (`A_prime`, `F_prime`, `B_prime`, `C_prime`, `D_prime`, `E_prime`, `H_prime`, `L_prime`).
- **Exchange Logic**: Supports single-cycle exchange mapping triggered by `ex_af` (accumulators and flags exchange) and `exx` (general-purpose pairs BC, DE, HL exchange) instruction strobes.
- **Physical Bank Muxing**: Swapping does not copy data; it toggles bank-selection select registers (`sel_af`, `sel_gp`), redirecting reads and writes on the next clock cycle to optimize timing and performance.

### 2. 4-bit Cycling ALU Core
- **Area-Saving Design**: Emulates the original Z80 silicon constraints by integrating a physical 4-bit ALU core.
- **2-Cycle Byte Operation**: To perform an 8-bit operation, the main FSM cycles twice:
  - **Cycle 1 (PHASE 0)**: Computes the lower 4 bits (nibble 0) and captures the half-carry output.
  - **Cycle 2 (PHASE 1)**: Computes the upper 4 bits (nibble 1) using the half-carry as carry-in, combines the results into an 8-bit output, computes final status flags, and triggers register writeback.

### 3. Physical Layout Automation (P&R Loop)
- **Synthesis Mapping**: Yosys synthesizes the RTL Verilog and maps it to a SkyWater 130nm standard cell target library.
- **Floorplan Clustering**: The `layout/floorplan.cfg` configuration file instructs the layout generation script to cluster primary and shadow register flip-flops tightly side-by-side. This layout minimizes parasitic RC wire delays, reduces register exchange routing lengths, and avoids skew.
- **GDSII/DEF Output**: Programmatic placement and Manhattan horizontal-trunk channel routing are performed, generating a finalized `z80_core.gds` layout file and `z80_core.def` structural definition file.

---

## 📁 Repository Structure

```text
z80_physical_core/
├── src/
│   └── z80_core.v           # Z80 Register Bank & 4-bit Cycling ALU Core
├── tb/
│   └── tb_z80.v             # Verification Testbench (loads registers, tests EXX/EX_AF & ALU)
├── layout/
│   ├── floorplan.cfg        # Register placement constraints (X/Y coordinates)
│   ├── synth.ys             # Yosys synthesis execution script
│   ├── sky130.lyp           # KLayout layer properties file (colors and styling)
│   ├── sky130_fd_sc_hd__tt_025C_1v80.lib # Mock Sky130 PDK Liberty library
│   └── generate_layout.py   # Netlist parser, placer & Manhattan channel router
├── Makefile                 # Cross-environment automation Makefile (WSL integration)
├── view_layout.bat          # Launches local Windows KLayout with GDS and LYP layers
└── README.md                # This documentation file
```

---

## 🛠 Compilation, Simulation, and Layout

The project Makefile uses cross-environment integration: if run on Windows, it prefixes Linux tools with `wsl`. Ensure Icarus Verilog (`iverilog`, `vvp`) and `yosys` are installed inside your default WSL Linux distribution.

### 1. Run Complete Pipeline (Simulation + Synthesis + Layout)
From the project root `z80_physical_core` on the Windows Host or inside WSL, run:
```cmd
make
```

### 2. Run Simulation Separately
Compiles the RTL, runs the verification testbench, and outputs the VCD waveform file:
```cmd
make sim
```
This produces `simulation.vcd` which tracks the active register index states.

### 3. Run Synthesis Separately
Synthesizes the design to standard cells and produces a gate-level netlist `synth_output.v`:
```cmd
make synth
```

### 4. Run Layout Automation Separately
Places and routes the gate-level netlist using the floorplan clustering constraints:
```cmd
make layout
```
This produces `layout/z80_core.gds` (GDSII layout file) and `layout/z80_core.def` (DEF physical placements file).

---

## 🎨 Layout Visualization (Windows KLayout)

To inspect the physical standard cell placement and routing layers from the global Windows host:
1. Double-click `view_layout.bat` or run from your command prompt:
   ```cmd
   view_layout.bat
   ```
2. This launches KLayout, loads the GDS layout `layout/z80_core.gds`, and applies the custom layer styling defined in `layout/sky130.lyp`.
