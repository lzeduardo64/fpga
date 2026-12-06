typedef unsigned char uint8_t;
typedef unsigned int uint32_t;
typedef int int32_t;

#define OUT_LED ((volatile uint8_t *)0x00002000u)
#define VRAM ((volatile uint8_t *)0x90000000u)
#define TIM_A ((volatile uint32_t *)0x00002004u)

extern const uint8_t p1w[];

int main(void) {
  for (unsigned i = 0; i < 19200; i++) {
    VRAM[i] = p1w[i];
  }
  *TIM_A = 27000000;

  while (1) {
    if (*TIM_A >= 27000000)
      *OUT_LED = *OUT_LED + 1;
  }
}
