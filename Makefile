BUILD ?= build
DEVICE = GW2AR-LV18QN88C8/I7
FAMILY = GW2A-18C
FREQ = 27

SRC = timing.v pll.v top.v tmds.v image.v led_controller.v cpu/cpu.v \
			cpu/rom.v cpu/ram.v cpu/bus.v cpu/addr_decoder.v cpu/inst_decoder.v cpu/alu.v
OBJ = $(SRC:%.v=$(BUILD)/%.json)

all: $(BUILD)/gate.fs

$(BUILD)/cpu/rom.json: $(BUILD)/program.hex cpu/rom.v

$(BUILD)/%.json: %.v
	@mkdir -p $(dir $@)
	yosys -p "read_verilog $<; hierarchy -top $(basename $(notdir $<)); proc; write_json $@"

$(BUILD)/gate.json: $(OBJ)
	yosys -p "read_json $(OBJ); synth_gowin -top top -json $@"

$(BUILD)/gate_pnr.json: $(BUILD)/gate.json gate.cst
	 nextpnr-himbaechel --json $< --write $@ --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=gate.cst --freq $(FREQ)

$(BUILD)/gate.fs: $(BUILD)/gate_pnr.json
	gowin_pack -d GW2A-18C -o $@ $^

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

TEST-SRC = cpu/bus.v cpu/addr_decoder.v cpu/cpu.v cpu/rom.v cpu/ram.v cpu/inst_decoder.v led_controller.v cpu/alu.v

test: $(BUILD)/program.hex
	iverilog -o test_bench.vvp test_bench.v $(TEST-SRC)
	vvp test_bench.vvp

check: $(BUILD)/gate.json gate.cst
	@nextpnr-himbaechel --json $< --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=gate.cst --freq $(FREQ) 2>&1 \
		| grep -E "Info:.*(LUT|DFF|BRAM|BSRAM|SSRAM|PLL|IOB|Max freq|utilization)"
