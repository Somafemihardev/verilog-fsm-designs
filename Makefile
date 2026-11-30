# Runs the tests and synthesis checks of every design (used by CI).
#
#   make test    simulate every design and fail if any check fails
#   make synth   synthesize every design with Yosys
#   make clean   delete all build folders

DESIGNS := fluid_level_controller uart coincidence_counter

.PHONY: test synth clean

test:
	@for d in $(DESIGNS); do $(MAKE) --no-print-directory -C $$d test || exit 1; done

synth:
	@for d in $(DESIGNS); do $(MAKE) --no-print-directory -C $$d synth || exit 1; done

clean:
	@for d in $(DESIGNS); do $(MAKE) --no-print-directory -C $$d clean; done
