typedef unsigned char uint8_t;
typedef unsigned short uint16_t;
typedef unsigned int uint32_t;

struct timer {
  volatile uint32_t count;
  volatile uint32_t flags;
};

struct uart {
  volatile uint8_t data;
  volatile uint8_t flags;
};

struct spi {
  volatile uint8_t data;
  volatile uint8_t cs;
};

#define OUT_LED ((volatile uint8_t *)0x10000000)
#define TIM_A ((struct timer *)0x10000010)
#define OUT_WS2812 ((volatile uint32_t *)0x10000020)
#define OUT_UART ((volatile struct uart *)0x10000030)
#define SPI_A ((struct spi *)0x10000040)
#define SPI_B ((struct spi *)0x10000050)
#define SDRAM ((volatile uint32_t *)0x20000000u)
#define VRAM ((volatile uint8_t *)0x90000000u)

#define DIV 10
#define TICKS (27000000 / DIV)

#define SPI_DATA_MASK 0x0FFu
#define SPI_XFER_BIT (1u << 8)
#define SPIA_STATUS (*(volatile uint32_t *)0x10000040)
#define SPIB_STATUS (*(volatile uint32_t *)0x10000050)

static void uart_putc(char c) {
  while (OUT_UART->flags & 1u) {
  }
  OUT_UART->data = (uint8_t)c;
  for (volatile int i = 0; i < 64; i++) {
  }
  while (OUT_UART->flags & 1u) {
  }
}

static void uart_puts(const char *s) {
  while (*s)
    uart_putc(*s++);
}

static void uart_puthex8(uint8_t val) {
  static const char hex[] = "0123456789ABCDEF";
  uart_putc(hex[(val >> 4) & 0x0Fu]);
  uart_putc(hex[val & 0x0Fu]);
}

/* ---------- SPI_B (SPI NOR Flash: leitura apenas) ---------- */

static uint8_t spib_transfer(uint8_t byte) {
  while (SPIB_STATUS & SPI_XFER_BIT) {
  }
  SPI_B->data = byte;
  while (SPIB_STATUS & SPI_XFER_BIT) {
  }
  return (uint8_t)(SPIB_STATUS & SPI_DATA_MASK);
}

static void flash_cs_assert(void) { SPI_B->cs = 0; }

static void flash_cs_deassert(void) {
  SPI_B->cs = 1;
  spib_transfer(0xFFu);
}

static void flash_read_jedec_id(uint8_t id[3]) {
  flash_cs_assert();
  spib_transfer(0x9Fu);
  id[0] = spib_transfer(0xFFu);
  id[1] = spib_transfer(0xFFu);
  id[2] = spib_transfer(0xFFu);
  flash_cs_deassert();
}

static void flash_read(uint32_t addr, uint8_t *buf, uint32_t len) {
  flash_cs_assert();
  spib_transfer(0x03u);
  spib_transfer((uint8_t)(addr >> 16));
  spib_transfer((uint8_t)(addr >> 8));
  spib_transfer((uint8_t)(addr));
  for (uint32_t i = 0; i < len; i++) {
    buf[i] = spib_transfer(0xFFu);
  }
  flash_cs_deassert();
}

static int flash_read_dump(uint32_t addr, uint32_t len) {
  uint8_t id[3];
  flash_read_jedec_id(id);

  uart_puts("\r\nJEDEC: ");
  uart_puthex8(id[0]);
  uart_putc(' ');
  uart_puthex8(id[1]);
  uart_putc(' ');
  uart_puthex8(id[2]);
  uart_puts("\r\n");

  if ((id[0] == 0x00u && id[1] == 0x00u && id[2] == 0x00u) ||
      (id[0] == 0xFFu && id[1] == 0xFFu && id[2] == 0xFFu)) {
    return -1;
  }

  uint8_t buf[64];
  while (len > 0) {
    uint32_t chunk = (len > sizeof(buf)) ? sizeof(buf) : len;
    flash_read(addr, buf, chunk);

    for (uint32_t i = 0; i < chunk; i++) {
      uart_puthex8(buf[i]);
      uart_putc(((i & 0x0Fu) == 0x0Fu) ? '\n' : ' ');
      if ((i & 0x0Fu) == 0x0Fu)
        uart_putc('\r');
    }

    addr += chunk;
    len -= chunk;
  }
  return 0;
}

int main(void) {
  *OUT_LED = 0;
  TIM_A->count = TICKS;

  SPI_A->cs = 1;
  SPI_B->cs = 1;
  spib_transfer(0xFFu);

  if (flash_read_dump(0x200000u, 64u) == 0) {
    *OUT_LED = 0x01;
  } else {
    *OUT_LED = 0x02;
  }

  while (1) {
    uint8_t flags = OUT_UART->flags;
    if ((flags & 2) && !(flags & 1)) {
      uint8_t data = OUT_UART->data;
      OUT_UART->data = data;

      if (data == 'f') {
        if (flash_read_dump(0x200000u, 64u) == 0) {
          *OUT_LED = 0x01;
        } else {
          *OUT_LED = 0x02;
        }
      }
    }
  }
}
