.section .text.init
.global _start

_start:
    la   sp, _stack_top
    call main

halt:
    j    halt

.section .rodata
.balign 4
.global img
img:
    .incbin "../build/img.bin" 
