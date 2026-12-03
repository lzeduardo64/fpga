.section .text
.global _start

_start:
    lui   x10, 0x2
    addi  x11, x0, 1

count_loop:
    sw    x11, 0(x10)
    jal   x1, delay
    addi  x11, x11, 1
    jal   x0, count_loop

delay:
    addi  x12, x0, 1000

outer_loop:
    lui   x13, 1
    addi  x13, x13, -721

inner_loop:
    addi  x13, x13, -1
    bne   x13, x0, inner_loop
    addi  x12, x12, -1
    bne   x12, x0, outer_loop
    jalr  x0, 0(x1)
