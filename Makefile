BUILD ?= build
DEVICE = GW2AR-LV18QN88C8/I7
FAMILY = GW2A-18C
FREQ = 27

SRC = timing.v pll.v top.v tmds.v image.v led_controller.v cpu/cpu.v \
			cpu/rom.v cpu/ram.v cpu/bus.v cpu/addr_decoder.v cpu/inst_decoder.v cpu/alu.v \
			cpu/gpu.v

all: $(BUILD)/gate.fs

$(BUILD)/gate.json: $(SRC) firmware
	yosys -p "read_verilog $(SRC); synth_gowin -top top -json $@"

$(BUILD)/gate_pnr.json: $(BUILD)/gate.json gate.cst
	 nextpnr-himbaechel --json $< --write $@ --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=gate.cst --freq $(FREQ)

$(BUILD)/gate.fs: $(BUILD)/gate_pnr.json
	gowin_pack -d $(FAMILY) -o $@ $^

$(BUILD)/firmware/program.bin: firmware

firmware:
	@$(MAKE) -C firmware

$(BUILD)/program.hex: $(BUILD)/firmware/program.bin
	od -An -v -tx4 $(BUILD)/firmware/program.bin | tr -s ' ' '\n' | sed '/^$$/d' > $@

.PHONY: upload flash clean test check firmware

upload: $(BUILD)/gate.fs 
	openFPGALoader -b tangnano20k $<

flash: $(BUILD)/gate.fs 
	openFPGALoader -b tangnano20k -f $^

clean:
	rm -rf $(BUILD)

TEST-SRC = cpu/bus.v cpu/addr_decoder.v cpu/cpu.v cpu/rom.v cpu/ram.v cpu/inst_decoder.v led_controller.v cpu/alu.v cpu/gpu.v \
						timing.v tmds.v gowin_stubs.v

test: $(BUILD)/program.hex
	iverilog -o test_bench.vvp test_bench.v $(TEST-SRC)
	vvp test_bench.vvp

