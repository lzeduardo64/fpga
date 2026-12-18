typedef unsigned char uint8_t;
typedef unsigned int uint32_t;

struct timer {
  volatile uint32_t count;
  volatile uint32_t flags;
};

struct uart {
  volatile uint8_t data;
  volatile uint8_t flags;
};

#define OUT_LED ((volatile uint8_t *)0x00002000u)
#define VRAM ((volatile uint8_t *)0x90000000u)
#define TIM_A ((struct timer *)0x00002004u)
#define OUT_WS2812 ((volatile uint32_t *)0x0000200Cu)
#define OUT_UART ((volatile struct uart *)0x00002010u)

#define DIV 10
#define TICKS (27000000 / DIV)

static uint32_t color_wheel(uint32_t pos) {
  uint32_t r, g, b;
  pos &= 0xFFu;

  if (pos < 85u) {
    uint32_t p3 = (pos << 1) + pos;
    r = 255u - p3;
    g = p3;
    b = 0u;
  } else if (pos < 170u) {
    uint32_t p = pos - 85u;
    uint32_t p3 = (p << 1) + p;
    r = 0u;
    g = 255u - p3;
    b = p3;
  } else {
    uint32_t p = pos - 170u;
    uint32_t p3 = (p << 1) + p;
    r = p3;
    g = 0u;
    b = 255u - p3;
  }

  r >>= 2;
  g >>= 2;
  b >>= 2;

  return (r << 16) | (g << 8) | b;
}

static const char msg[] = "Hello World!";

int main(void) {
  uint32_t hue = 0;
  uint32_t cnt = 0;

  *OUT_LED = 0;
  TIM_A->count = TICKS;
  *OUT_WS2812 = color_wheel(hue);

  for (unsigned i = 0; i < 19200; i++) {
    VRAM[i] = 0;
  }

  int idx = 0;

  while (1) {
    uint8_t flags = OUT_UART->flags;
    if ((flags & 2) && !(flags & 1)) {
      uint8_t data = OUT_UART->data;
      OUT_UART->data = data;
      *OUT_LED = data;
    }

    if (TIM_A->flags != 0u) {
      hue += 4u;
      *OUT_WS2812 = color_wheel(hue);

      /* cnt++;
       if (cnt % DIV == 0) {
         *OUT_LED = *OUT_LED + 1;
       }*/
    }
  }
}
