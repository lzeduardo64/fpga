typedef unsigned int uint32_t;
typedef int int32_t;

#define OUT_LED ((volatile uint32_t *)0x00002000u)

static void delay(void) {
  for (uint32_t i = 1800000u; i > 0u; i--) {
    __asm__("nop");
  }
}

int main(void) {
  uint32_t count = 0;

  while (1) {
    *OUT_LED = count;
    delay();
    count++;
  }
}
