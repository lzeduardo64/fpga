BUILD ?= build
DEVICE = GW2AR-LV18QN88C8/I7
FAMILY = GW2A-18C
FREQ = 27

SRC = timing.v pll.v top.v tmds.v led_controller.v cpu/cpu.v \
			cpu/rom.v cpu/ram.v cpu/addr_decoder.v cpu/inst_decoder.v cpu/alu.v \
			cpu/gpu.v timer.v cpu/reg_file.v cpu/multiplier.v cpu/divider.v ws2812.v uart.v \
			sdram.v spi.v

all: $(BUILD)/gate.fs

$(BUILD)/gate.json: $(SRC) $(BUILD)/program.hex
	yosys -p "read_verilog $(SRC); synth_gowin -top top -json $@"

$(BUILD)/gate_pnr.json: $(BUILD)/gate.json gate.cst
	 nextpnr-himbaechel --json $< --write $@ --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=gate.cst --freq $(FREQ)

$(BUILD)/gate.fs: $(BUILD)/gate_pnr.json
	gowin_pack --mspi_as_gpio -d $(FAMILY) -o $@ $^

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

flash-firmware: firmware
	openFPGALoader -b tangnano20k --external-flash -o 0x200000 $(BUILD)/firmware/program.bin

clean:
	rm -rf $(BUILD)

TEST-SRC = cpu/addr_decoder.v cpu/cpu.v cpu/rom.v cpu/ram.v cpu/inst_decoder.v led_controller.v cpu/alu.v top.v  timer.v \
					cpu/reg_file.v  cpu/multiplier.v cpu/divider.v tests/gpu_stub.v
						
test: $(BUILD)/program.hex
	@mkdir -p $(BUILD)
	iverilog -g2012 -o $(BUILD)/test_bench.vvp tests/test_bench.v $(TEST-SRC)
	vvp $(BUILD)/test_bench.vvp

