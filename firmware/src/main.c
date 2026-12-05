typedef unsigned char uint8_t;
typedef unsigned int uint32_t;
typedef int int32_t;

#define OUT_LED ((volatile uint32_t *)0x00002000u)
#define VRAM ((volatile uint8_t *)0x90000000u)

static void delay(void) {
  for (uint32_t i = 1800000u; i > 0u; i--) {
    __asm__("nop");
  }
}

extern const uint8_t p1w[];

int main(void) {
  uint32_t count = 0;

  for (unsigned i = 0; i < 19200; i++) {
    VRAM[i] = p1w[i];
  }

  while (1) {
    *OUT_LED = count;
    delay();
    count++;
  }
}
