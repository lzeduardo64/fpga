.section .text
.global _start

_start:
    lui  x3, 0x2        # x3 = 0x00002000 (endereço dos LEDs)
    addi x1, x0, 0x15   # x1 = 0x00000015
    sw   x1, 0(x3)      # LEDs = 0b010101
