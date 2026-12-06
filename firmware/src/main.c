typedef unsigned char uint8_t;
typedef unsigned int uint32_t;
typedef int int32_t;

struct timer {
  uint32_t count;
  uint32_t flags;
};

#define OUT_LED ((volatile uint8_t *)0x00002000u)
#define VRAM ((volatile uint8_t *)0x90000000u)
#define TIM_A ((volatile struct timer *)0x00002004u)

extern const uint8_t img[];

int main(void) {
  TIM_A->count = 27000000 + 1;
  for (unsigned i = 0; i < 19200; i++) {
    VRAM[i] = img[i];
  }

  while (1) {
    if (TIM_A->flags != 0) {
      *OUT_LED = *OUT_LED + 1;
    }
  }
}
