# UART transmitter and receiver: simulate, test, view waveforms, synthesize
#
#   make sim     compile and run the testbench (prints PASS/FAIL per test)
#   make test    same, but fails if any check failed (used by CI)
#   make wave    open the waveform in GTKWave, zoomed to fit, signals pre-loaded
#   make plot    redraw docs/waveform.png from the simulation
#   make synth   synthesize with Yosys, print cell counts, reject latches
#   make clean   delete build/

NAME  := uart
RTL   := rtl/uart_tx.v rtl/uart_rx.v
TB    := tb/tb_$(NAME).v
TOPS  := uart_tx uart_rx
BUILD := build

.PHONY: sim test wave plot synth clean

sim: $(BUILD)/sim.log

$(BUILD)/sim.vvp: $(RTL) $(TB) | $(BUILD)
	iverilog -g2005 -Wall -o $@ $(RTL) $(TB)

$(BUILD)/sim.log: $(BUILD)/sim.vvp
	cd $(BUILD) && vvp -n sim.vvp | tee sim.log

test: $(BUILD)/sim.log
	@grep -q "ALL .* CHECKS PASSED" $(BUILD)/sim.log \
		&& echo "$(NAME): PASS" \
		|| (echo "$(NAME): FAIL"; exit 1)

wave: $(BUILD)/sim.log
	gtkwave --rcvar 'do_initial_zoom_fit yes' $(BUILD)/$(NAME).vcd docs/$(NAME).gtkw

plot: $(BUILD)/sim.log
	python3 ../scripts/plot_vcd.py --from 0 --to 4.2 $(BUILD)/$(NAME).vcd docs/waveform.png \
		tx_start "tx_data:hex" tx_busy tx tx_done rx_valid "rx_data:hex" rx_error

synth: | $(BUILD)
	@for top in $(TOPS); do \
		yosys -q -p "read_verilog $(RTL); synth -top $$top -flatten; tee -q -o $(BUILD)/synth_$$top.txt stat" || exit 1; \
		echo "== $$top"; grep -E "Number of cells|DFF" $(BUILD)/synth_$$top.txt; \
		if grep -q DLATCH $(BUILD)/synth_$$top.txt; then echo "ERROR: latch inferred in $$top"; exit 1; fi; \
	done

$(BUILD):
	mkdir -p $@

clean:
	rm -rf $(BUILD)
