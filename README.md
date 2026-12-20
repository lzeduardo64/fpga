# Console FPGA
Implementação de um console minimo utilizando a placa Sipeed Tang Nano 20k.

O objetivo final desse projeto é fazer um dispositivo capaz de gerar graficos 3D simples com um pequeno firmware capaz de 
carregar um pequeno OS pelo microsd. Como se fosse um pequeno console.

## Estrutura
- CPU RISC V IM 
- GPU com gráficos simples 
- Encoder HDMI
- Alguns perifericos

### Memory Map
| Endereço Inicial | Endereço Final | Tamanho | Região | Acesso |
| :--- | :--- | :--- | :--- | :--- |
| `0x0000_0000` | `0x0000_1FFF` | 8 KB | RAM | R / W |
| `0x1000_0000` | `0x1000_0000` | 1 B | LEDs | R / W |
| `0x1000_0010` | `0x1000_0014` | 8 B | TIMER | R / W |
| `0x1000_0030` | `0x1000_0030` | 4 B | WS2812 | R / W |
| `0x2000_0000` | `0x201F_FFFF` | 2MB | SDRAM | R / W |
| `0x8000_0000` | `0x8000_5FFF` | 24 KB | ROM | R |
| `0x9000_0000` | `0x9000_4AFF` | 18 KB | VRAM | W |

## Compilação
Para este projeto, utilizei o [OSS-CAD-SUITE](https://github.com/yosyshq/oss-cad-suite-build) para obter os programas.
Baixe a toolchain e ative o ambiente:
```
source oss-cad-suite/environment
```

Para compilar o projeto, basta rodar
```
make
```

Para fazer upload do projeto para uma placa na SRAM
```
make upload
```

Para gravar o projeto na memória flash da placa:
```
make flash
```

Ou então, para testar o projeto sem utilizar a placa:
```
make test
```
