.section .text
.global _start

_start:
    lui   x10, 0x2
    addi  x11, x0, 1

loop:
    sw    x11, 0(x10)
    jal   x1, increment
    jal   x0, loop

increment:
    addi  x11, x11, 1
    jalr  x0, 0(x1)
