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
#define SDRAM ((volatile uint32_t *)0x20000000u)
#define VRAM ((volatile uint8_t *)0x90000000u)

#define DIV 10
#define TICKS (27000000 / DIV)

#define SPI_DATA_MASK 0x0FFu
#define SPI_XFER_BIT (1u << 8)
#define SPI_STATUS (*(volatile uint32_t *)0x10000040)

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

static void uart_puthex32(uint32_t val) {
  uart_puthex8((uint8_t)(val >> 24));
  uart_puthex8((uint8_t)(val >> 16));
  uart_puthex8((uint8_t)(val >> 8));
  uart_puthex8((uint8_t)(val));
}

static uint16_t read_u16_le(const uint8_t *p) {
  return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t read_u32_le(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

static uint8_t spi_transfer(uint8_t byte) {
  while (SPI_STATUS & SPI_XFER_BIT) {
  }
  SPI_A->data = byte;
  while (SPI_STATUS & SPI_XFER_BIT) {
  }
  return (uint8_t)(SPI_STATUS & SPI_DATA_MASK);
}

static uint8_t sd_send_cmd(uint8_t cmd, uint32_t arg, uint8_t crc) {
  SPI_A->cs = 1;
  spi_transfer(0xFF);
  SPI_A->cs = 0;
  spi_transfer(0xFF);

  spi_transfer(0x40 | cmd);
  spi_transfer((uint8_t)(arg >> 24));
  spi_transfer((uint8_t)(arg >> 16));
  spi_transfer((uint8_t)(arg >> 8));
  spi_transfer((uint8_t)(arg));
  spi_transfer(crc);

  uint8_t resp = 0xFF;
  for (int i = 0; i < 16; i++) {
    resp = spi_transfer(0xFF);
    if ((resp & 0x80u) == 0)
      break;
  }
  return resp;
}

static void sd_deselect(void) {
  SPI_A->cs = 1;
  spi_transfer(0xFF);
}

static int sd_init(void) {
  SPI_A->cs = 1;
  for (int i = 0; i < 10; i++)
    spi_transfer(0xFF);

  uint8_t r = sd_send_cmd(0, 0, 0x95);
  sd_deselect();
  uart_puts("CMD0: ");
  uart_puthex8(r);
  uart_puts("\r\n");
  if (r != 0x01)
    return -1;

  r = sd_send_cmd(8, 0x000001AAu, 0x87);
  uint8_t r7[4];
  for (int i = 0; i < 4; i++)
    r7[i] = spi_transfer(0xFF);
  sd_deselect();
  uart_puts("CMD8: ");
  uart_puthex8(r);
  for (int i = 0; i < 4; i++) {
    uart_putc(' ');
    uart_puthex8(r7[i]);
  }
  uart_puts("\r\n");

  int ok = 0;
  for (int retry = 0; retry < 1000; retry++) {
    r = sd_send_cmd(55, 0, 0x65);
    sd_deselect();
    if (r > 0x01)
      break;

    r = sd_send_cmd(41, 0x40000000u, 0x77);
    sd_deselect();
    if (r == 0x00) {
      ok = 1;
      break;
    }
  }
  uart_puts("ACMD41: ");
  uart_puthex8(r);
  uart_puts("\r\n");
  return ok ? 0 : -2;
}

static int sd_read_sector(uint32_t sector, uint8_t *buf) {
  uint8_t r = sd_send_cmd(17, sector, 0xFF);
  if (r != 0x00) {
    sd_deselect();
    uart_puts("CMD17 ERR: ");
    uart_puthex8(r);
    uart_puts("\r\n");
    return -1;
  }

  uint8_t token = 0xFF;
  for (int i = 0; i < 50000; i++) {
    token = spi_transfer(0xFF);
    if (token != 0xFF)
      break;
  }
  if (token != 0xFE) {
    sd_deselect();
    uart_puts("TOKEN ERR: ");
    uart_puthex8(token);
    uart_puts("\r\n");
    return -2;
  }

  for (int i = 0; i < 512; i++) {
    buf[i] = spi_transfer(0xFF);
  }

  spi_transfer(0xFF);
  spi_transfer(0xFF);

  sd_deselect();
  return 0;
}

typedef struct {
  uint32_t part_start;
  uint32_t bytes_per_sector;
  uint32_t sectors_per_cluster;
  uint32_t fat_start_sector;
  uint32_t data_start_sector;
  uint32_t root_cluster;
} fat32_info_t;

static fat32_info_t fs;
static uint8_t sector_buf[512];

static uint32_t cluster_to_sector(uint32_t cluster) {
  return fs.data_start_sector + (cluster - 2u) * fs.sectors_per_cluster;
}

static int fat32_mount(uint32_t part_lba) {
  if (sd_read_sector(part_lba, sector_buf) != 0) {
    uart_puts("Erro ao ler BPB\r\n");
    return -1;
  }

  if (sector_buf[510] != 0x55 || sector_buf[511] != 0xAA) {
    uart_puts("Assinatura FAT32 invalida!\r\n");
    return -2;
  }

  uint16_t bytes_per_sec = read_u16_le(&sector_buf[11]);
  uint8_t sec_per_clus = sector_buf[13];
  uint16_t rsvd_secs = read_u16_le(&sector_buf[14]);
  uint8_t num_fats = sector_buf[16];
  uint32_t fat_size_32 = read_u32_le(&sector_buf[36]);
  uint32_t root_clus = read_u32_le(&sector_buf[44]);

  fs.part_start = part_lba;
  fs.bytes_per_sector = bytes_per_sec;
  fs.sectors_per_cluster = sec_per_clus;
  fs.fat_start_sector = part_lba + rsvd_secs;
  fs.data_start_sector = fs.fat_start_sector + (uint32_t)num_fats * fat_size_32;
  fs.root_cluster = root_clus;

  uart_puts("FAT32 montado!\r\n");
  uart_puts("  FAT start : 0x");
  uart_puthex32(fs.fat_start_sector);
  uart_puts("\r\n");
  uart_puts("  Data start: 0x");
  uart_puthex32(fs.data_start_sector);
  uart_puts("\r\n");
  uart_puts("  Sec/Clus  : 0x");
  uart_puthex8(fs.sectors_per_cluster);
  uart_puts("\r\n");
  uart_puts("  Root Clus : 0x");
  uart_puthex32(fs.root_cluster);
  uart_puts("\r\n");
  return 0;
}

static void fat32_list_root(void) {
  uint32_t sector = cluster_to_sector(fs.root_cluster);

  uart_puts("\r\n--- Arquivos no diretorio raiz ---\r\n");

  for (uint32_t s = 0; s < fs.sectors_per_cluster; s++) {
    if (sd_read_sector(sector + s, sector_buf) != 0) {
      uart_puts("Erro lendo diretorio\r\n");
      return;
    }

    for (uint32_t e = 0; e < 512; e += 32) {
      uint8_t first = sector_buf[e];
      uint8_t attr = sector_buf[e + 11];

      if (first == 0x00) {
        return;
      }
      if (first == 0xE5) {
        continue;
      }
      if ((attr & 0x0F) == 0x0F) {
        continue;
      }
      if (attr & 0x08) {
        continue;
      }

      for (int i = 0; i < 8; i++) {
        if (sector_buf[e + i] != ' ')
          uart_putc((char)sector_buf[e + i]);
      }
      if (sector_buf[e + 8] != ' ') {
        uart_putc('.');
        for (int i = 8; i < 11; i++) {
          if (sector_buf[e + i] != ' ')
            uart_putc((char)sector_buf[e + i]);
        }
      }

      if (attr & 0x10) {
        uart_puts("  <DIR>");
      }

      uint32_t clus_hi = read_u16_le(&sector_buf[e + 20]);
      uint32_t clus_lo = read_u16_le(&sector_buf[e + 26]);
      uint32_t cluster = (clus_hi << 16) | clus_lo;
      uint32_t size = read_u32_le(&sector_buf[e + 28]);

      uart_puts("  [clus=0x");
      uart_puthex32(cluster);
      uart_puts(" size=0x");
      uart_puthex32(size);
      uart_puts("]\r\n");
    }
  }
}

int main(void) {
  *OUT_LED = 0;
  TIM_A->count = TICKS;

  uart_puts("\r\n--- FAT32 TEST ---\r\n");

  if (sd_init() == 0) {
    if (fat32_mount(32768u) == 0) {
      fat32_list_root();
      *OUT_LED = 0x01;
    } else {
      *OUT_LED = 0x02;
    }
  } else {
    *OUT_LED = 0x04;
  }

  while (1) {
    uint8_t flags = OUT_UART->flags;
    if ((flags & 2) && !(flags & 1)) {
      uint8_t data = OUT_UART->data;
      OUT_UART->data = data;

      if (data == 'r') {
        uart_puts("\r\n--- Relendo FAT32 ---\r\n");
        if (sd_init() == 0 && fat32_mount(32768u) == 0) {
          fat32_list_root();
          *OUT_LED = 0x01;
        } else {
          *OUT_LED = 0x02;
        }
      }
    }
  }
}
