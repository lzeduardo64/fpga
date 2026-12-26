/* Teste da SDRAM (8 MB em 0x20000000) para RV32, sem libc. */
typedef unsigned char uint8_t;
typedef unsigned short uint16_t;
typedef unsigned int uint32_t;

struct uart {
  volatile uint8_t data;
  volatile uint8_t flags;
};

#define OUT_LED ((volatile uint8_t *)0x10000000)
#define OUT_UART ((struct uart *)0x10000030)

#define SDRAM_BASE 0x20000000u
#define SDRAM_SIZE (8u * 1024u * 1024u)
#define MAX_PRINT 8u

/* ---------- UART ---------- */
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

static void uart_puthex32(uint32_t v) {
  uart_puts("0x");
  for (int shift = 28; shift >= 0; shift -= 4)
    uart_putc("0123456789ABCDEF"[(v >> shift) & 0xFu]);
}

/* ---------- Padrao ---------- */
/* xorshift32 e bijetivo: palavras diferentes geram valores diferentes */
static uint32_t pattern(uint32_t word, uint32_t seed) {
  uint32_t x = word ^ seed;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  return x;
}

/* Valor que deve ser lido em 'addr' com 'size' bytes (little-endian) */
static uint32_t expected_at(uint32_t addr, int size, int sign, uint32_t seed,
                            uint32_t inv) {
  uint32_t w = pattern((addr - SDRAM_BASE) >> 2, seed) ^ inv;
  uint32_t v = w >> ((addr & 3u) * 8u);

  if (size == 1)
    return sign ? (uint32_t)(int)(signed char)v : (v & 0xFFu);
  if (size == 2)
    return sign ? (uint32_t)(int)(short)v : (v & 0xFFFFu);
  return w;
}

/* ---------- Acesso ---------- */
static void write_mem(uint32_t addr, int size, uint32_t v) {
  if (size == 1)
    *(volatile uint8_t *)addr = (uint8_t)v; /* sb */
  else if (size == 2)
    *(volatile uint16_t *)addr = (uint16_t)v; /* sh */
  else
    *(volatile uint32_t *)addr = v; /* sw */
}

static uint32_t read_mem(uint32_t addr, int size, int sign) {
  if (size == 1) {
    if (sign)
      return (uint32_t)(int)*(volatile signed char *)addr; /* lb */
    return *(volatile uint8_t *)addr;                      /* lbu */
  }
  if (size == 2) {
    if (sign)
      return (uint32_t)(int)*(volatile short *)addr; /* lh */
    return *(volatile uint16_t *)addr;               /* lhu */
  }
  return *(volatile uint32_t *)addr; /* lw */
}

/* ---------- Diagnostico ---------- */
static void diagnose(uint32_t addr, int wsize, int rsize, uint32_t seed,
                     uint32_t inv, uint32_t exp, uint32_t got, uint32_t again) {
  uart_puts("  suspeita: ");

  if (again == exp) {
    uart_puts("releitura certa -> captura da leitura (dout/timing)\r\n");
    return;
  }

  /* O valor lido pertence a um endereco que difere em um bit? */
  if (rsize == 4) {
    for (int bit = 2; bit < 23; bit++) {
      uint32_t other = SDRAM_BASE + ((addr - SDRAM_BASE) ^ (1u << bit));
      if (got == expected_at(other, 4, 0, seed, inv)) {
        uart_puts("dado de ");
        uart_puthex32(other);
        uart_puts(" -> mapeamento banco/linha/coluna\r\n");
        return;
      }
    }
  }

  if (wsize < 4)
    uart_puts("escrita parcial -> DQM ou dq_out\r\n");
  else if (rsize < 4)
    uart_puts("leitura parcial -> selecao de byte/sinal na CPU ou bus\r\n");
  else
    uart_puts("dado corrompido -> timing, linha de dados ou refresh\r\n");
}

/* ---------- Uma fase: escreve tudo, depois le tudo ---------- */
static uint32_t run_phase(const char *name, int wsize, int rsize, int sign,
                          uint32_t seed, uint32_t inv) {
  uint32_t end = SDRAM_BASE + SDRAM_SIZE;
  uint32_t errors = 0;

  uart_puts("\r\n== ");
  uart_puts(name);
  uart_puts(" ==\r\nescrevendo ");
  for (uint32_t a = SDRAM_BASE; a < end; a += (uint32_t)wsize) {
    write_mem(a, wsize, expected_at(a, wsize, 0, seed, inv));
    if ((a & 0xFFFFFu) == 0)
      uart_putc('.');
  }

  uart_puts("\r\nlendo      ");
  for (uint32_t a = SDRAM_BASE; a < end; a += (uint32_t)rsize) {
    uint32_t got = read_mem(a, rsize, sign);
    uint32_t exp = expected_at(a, rsize, sign, seed, inv);

    if ((a & 0xFFFFFu) == 0)
      uart_putc('.');

    if (got == exp)
      continue;

    errors++;
    if (errors > MAX_PRINT)
      continue;

    uint32_t again = read_mem(a, rsize, sign);
    uart_puts("\r\nERRO em ");
    uart_puthex32(a);
    uart_puts("\r\n  esperado ");
    uart_puthex32(exp);
    uart_puts("  lido ");
    uart_puthex32(got);
    uart_puts("\r\n  xor      ");
    uart_puthex32(exp ^ got);
    uart_puts("  releitura ");
    uart_puthex32(again);
    uart_puts("\r\n");
    diagnose(a, wsize, rsize, seed, inv, exp, got, again);
  }

  uart_puts("\r\nerros: ");
  uart_puthex32(errors);
  uart_puts("\r\n");
  return errors;
}

/* ---------- Retencao (auto-refresh) ---------- */
static uint32_t retention_test(void) {
  uint32_t end = SDRAM_BASE + SDRAM_SIZE;
  uint32_t errors = 0;

  uart_puts("\r\n== retencao ==\r\n");
  for (uint32_t a = SDRAM_BASE; a < end; a += 4)
    write_mem(a, 4, expected_at(a, 4, 0, 0xC0FFEE00u, 0));

  uart_puts("esperando...\r\n");
  for (volatile uint32_t i = 0; i < 10000000u; i++) {
  }

  for (uint32_t a = SDRAM_BASE; a < end; a += 4) {
    uint32_t got = read_mem(a, 4, 0);
    if (got == expected_at(a, 4, 0, 0xC0FFEE00u, 0))
      continue;
    if (errors++ < MAX_PRINT) {
      uart_puts("ERRO em ");
      uart_puthex32(a);
      uart_puts(" lido ");
      uart_puthex32(got);
      uart_puts(" -> conferir refresh\r\n");
    }
  }

  uart_puts("erros: ");
  uart_puthex32(errors);
  uart_puts("\r\n");
  return errors;
}

static void run_sdram_test(void) {
  uint32_t total = 0;
  *OUT_LED = 0;

  total += run_phase("sw / lw", 4, 4, 0, 0x12345678u, 0);
  total += run_phase("sw / lw invertido", 4, 4, 0, 0x12345678u, 0xFFFFFFFFu);
  total += run_phase("sh / lhu", 2, 2, 0, 0xA5A51234u, 0);
  total += run_phase("sb / lbu", 1, 1, 0, 0x5A5A4321u, 0);
  total += run_phase("sh / lw", 2, 4, 0, 0x0BADF00Du, 0);
  total += run_phase("sb / lw", 1, 4, 0, 0xDEADBEEFu, 0);
  total += run_phase("sw / lh", 4, 2, 1, 0x13579BDFu, 0);
  total += run_phase("sw / lb", 4, 1, 1, 0x2468ACE0u, 0);
  total += retention_test();

  uart_puts("\r\nTOTAL de erros: ");
  uart_puthex32(total);
  uart_puts(total ? "  FAIL\r\n" : "  OK\r\n");
  *OUT_LED = total ? 0x02 : 0x01;
}

int main(void) {
  run_sdram_test();

  while (1) {
    uint8_t flags = OUT_UART->flags;
    if ((flags & 2) && !(flags & 1)) {
      if (OUT_UART->data == 't')
        run_sdram_test();
    }
  }
}
