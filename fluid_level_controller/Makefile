# Fluid level controller: simulate, test, view waveforms, synthesize
#
#   make sim     compile and run the testbench (prints PASS/FAIL per test)
#   make test    same, but fails if any check failed (used by CI)
#   make wave    open the waveform in GTKWave with the signals pre-loaded
#   make plot    redraw docs/waveform.png from the simulation
#   make synth   synthesize with Yosys, print the cell count, reject latches
#   make clean   delete build/

TOP   := fluid_level_controller
RTL   := rtl/debounce.v rtl/fluid_level_controller.v
TB    := tb/tb_$(TOP).v
BUILD := build

.PHONY: sim test wave plot synth clean

sim: $(BUILD)/sim.log

$(BUILD)/sim.vvp: $(RTL) $(TB) | $(BUILD)
	iverilog -g2005 -Wall -o $@ $(RTL) $(TB)

$(BUILD)/sim.log: $(BUILD)/sim.vvp
	cd $(BUILD) && vvp -n sim.vvp | tee sim.log

test: $(BUILD)/sim.log
	@grep -q "ALL .* CHECKS PASSED" $(BUILD)/sim.log \
		&& echo "$(TOP): PASS" \
		|| (echo "$(TOP): FAIL"; exit 1)

wave: $(BUILD)/sim.log
	gtkwave $(BUILD)/$(TOP).vcd docs/$(TOP).gtkw

plot: $(BUILD)/sim.log
	python3 ../scripts/plot_vcd.py $(BUILD)/$(TOP).vcd docs/waveform.png \
		rst_n enable sensor_low sensor_high sensor_overflow fault_clear \
		"state=IDLE,FILL,HOLD,FAULT" pump_on alarm \
		"fault_code=NONE,OVERFLOW,SENSOR,TIMEOUT"

synth: | $(BUILD)
	yosys -q -p "read_verilog $(RTL); synth -top $(TOP) -flatten; tee -q -o $(BUILD)/synth_stat.txt stat"
	@cat $(BUILD)/synth_stat.txt
	@if grep -q DLATCH $(BUILD)/synth_stat.txt; then echo "ERROR: latch inferred"; exit 1; fi

$(BUILD):
	mkdir -p $@

clean:
	rm -rf $(BUILD)
