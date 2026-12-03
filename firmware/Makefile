PREFIX = riscv32-linux-gnu-

AS = $(PREFIX)as
AS_FLAGS = -march=rv32i -mabi=ilp32

LD = $(PREFIX)ld 
LD_FLAGS = -m elf32lriscv -T linker.ld

OBJCPY = $(PREFIX)objcopy

BUILD = ../build/firmware

SRC = program.s
OBJ = $(SRC:%.s=$(BUILD)/%.o)

all: $(BUILD)/program.bin

$(BUILD)/%.o: src/%.s
	@mkdir -p $(dir $@)
	$(AS) $(AS_FLAGS) $^ -o $(BUILD)/program.o

$(BUILD)/program.bin: $(OBJ)
	$(LD) $(LD_FLAGS) $^ -o $(BUILD)/program.elf
	$(OBJCPY) -O binary $(BUILD)/program.elf $(BUILD)/program.bin

.PHONY: clean

clean:
	rm -rf $(BUILD)
