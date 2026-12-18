PREFIX = ./xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-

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

toolchain: 
	@wget https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v15.2.0-1/xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz
	@tar -xvf xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz
	@rm xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz

.PHONY: clean toolchain

clean:
	rm -rf $(BUILD)
