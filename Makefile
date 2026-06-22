# Master Makefile for z80_physical_core
# Supports running from Windows Host (via WSL) or natively inside WSL.

ifeq ($(OS),Windows_NT)
    WSL = wsl
else
    WSL =
endif

.PHONY: all sim synth layout clean

all: sim synth layout

sim:
	$(WSL) iverilog -o tb_z80.vvp -Isrc src/z80_core.v tb/tb_z80.v
	$(WSL) vvp tb_z80.vvp

synth:
	$(WSL) yosys -s layout/synth.ys

layout:
	$(WSL) python3 layout/generate_layout.py synth_output.v layout/floorplan.cfg layout/z80_core.gds layout/z80_core.def

clean:
	$(WSL) rm -f tb_z80.vvp simulation.vcd synth_output.v synth_report.txt layout/z80_core.gds layout/z80_core.def
