PREFIX = riscv32-linux-gnu-

ARCH = rv32im
ABI  = ilp32

AS = $(PREFIX)as
AS_FLAGS = -march=$(ARCH) -mabi=$(ABI)

CC = $(PREFIX)gcc
CC_FLAGS = -march=$(ARCH) -mabi=$(ABI) -ffreestanding -O2 -Wall -Wextra

LD = $(PREFIX)ld
LD_FLAGS = -m elf32lriscv -T linker.ld -nostdlib

OBJCPY = $(PREFIX)objcopy

BUILD = ../build/firmware

SRC_C = main.c
SRC_S = crt0.s
OBJ   = $(SRC_C:%.c=$(BUILD)/%.o) $(SRC_S:%.s=$(BUILD)/%.o)

all: $(BUILD)/program.bin

$(BUILD)/%.o: src/%.c
	@mkdir -p $(dir $@)
	$(CC) $(CC_FLAGS) -c $^ -o $@

$(BUILD)/%.o: src/%.s
	@mkdir -p $(dir $@)
	$(AS) $(AS_FLAGS) $^ -o $@

$(BUILD)/program.bin: $(OBJ)
	$(LD) $(LD_FLAGS) $^ -o $(BUILD)/program.elf
	$(OBJCPY) -O binary $(BUILD)/program.elf $(BUILD)/program.bin

.PHONY: clean

clean:
	rm -rf $(BUILD)
