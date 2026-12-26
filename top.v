module top (
    input wire b_clk,       
    output wire tmds_clk_p,
    output wire tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n,
    output wire [5:0] leds,
    output wire ws2812,
    output wire uart_tx,
    input wire uart_rx,

    output wire spi_clk,
    output wire spi_mosi,
    input wire spi_miso,
    output wire spi_cs,

    output wire flash_spi_clk,
    output wire flash_spi_mosi,
    input wire flash_spi_miso,
    output wire flash_spi_cs,

    output wire O_sdram_clk,
    output wire O_sdram_cke,
    output wire O_sdram_cs_n,
    output wire O_sdram_cas_n,
    output wire O_sdram_ras_n,
    output wire O_sdram_wen_n,
    output wire [3:0] O_sdram_dqm,
    output wire [10:0] O_sdram_addr,
    output wire [1:0] O_sdram_ba,
    inout wire [31:0] IO_sdram_dq
);

    wire rst;
    assign rst = 0;

    wire [31:0] addr;
    wire ram_en, rom_en, led_en, gpu_en, tim_a_en, led_ws2812_en, uart_en, sdram_en, spia_en, spib_en;
    wire [31:0] ram_data_out, rom_data_out, led_data_out, gpu_data_out, tim_a_data_out, led_ws2812_data, uart_dout, sdram_data_out;
    wire [31:0] spia_data_out, spib_data_out;
    wire cpu_write;

    wire [31:0] cpu_data_out;
    wire [31:0] cpu_data_in;
    assign cpu_data_in = ram_en ? ram_data_out
                        : rom_en ? rom_data_out
                        : led_en ? {26'd0, led_data_out[5:0]}
                        : gpu_en ? gpu_data_out
                        : tim_a_en ? tim_a_data_out
                        : led_ws2812_en ? {8'd0, led_ws2812_data[23:0]}
                        : uart_en ? uart_dout
                        : sdram_en ? sdram_data_out
                        : spia_en ? spia_data_out
                        : spib_en ? spib_data_out
                        : 32'h00000000;

    wire [2:0] cpu_funct3;

    wire sdram_ready;
    wire mem_ready = sdram_en ? sdram_ready : 1'b1;

  
    addr_decoder decoder(
        .addr,
        .rom_en,
        .ram_en,
        .led_en,
        .gpu_en,
        .tim_a_en,
        .led_ws2812_en,
        .uart_en,
        .sdram_en,
        .spia_en,
        .spib_en
    );

    cpu core(
        .clk(b_clk),
        .addr,
        .write(cpu_write),
        .data_in(cpu_data_in),
        .data_out(cpu_data_out),
        .rst,
        .funct3(cpu_funct3),
        .mem_ready
    );

    ram ram_inst(
        .clk(b_clk),
        .enable(ram_en),
        .write(cpu_write),
        .data_in(cpu_data_out),
        .data_out(ram_data_out),
        .addr,
        .width(cpu_funct3)
    );

     rom rom_inst(
        .clk(b_clk),
        .enable(rom_en),
        .data_out(rom_data_out),
        .addr
    );

    led_controller led_ctrl(
        .clk(b_clk),
        .leds,
        .data_in(cpu_data_out[5:0]),
        .data_out(led_data_out[5:0]),
        .enable(led_en & cpu_write),
        .rst
    );

    gpu i_gpu(
        .clk(b_clk),
        .enable(gpu_en),
        .addr,
        .data_in(cpu_data_out),
        .write(cpu_write),

        .tmds_clk_p,
        .tmds_clk_n,
        .tmds_d_p,
        .tmds_d_n
    );

    timer tim_a(
        .clk(b_clk),
        .write(cpu_write),
        .enable(tim_a_en),
        .data_in(cpu_data_out),
        .data_out(tim_a_data_out),
        .addr
    );

    ws2812_ctrl i_ws2812(
        .rgb_color(cpu_data_out[23:0]),
        .clk(b_clk),
        .data(ws2812),
        .saved_color_out(led_ws2812_data[23:0]),
        .en_write(led_ws2812_en)
    );

    uart i_uart(
        .clk(b_clk),
        .en(uart_en),
        .din(cpu_data_out[7:0]),
        .tx(uart_tx),
        .rx(uart_rx),
        .write(cpu_write),
        .dout(uart_dout),
        .addr
    );


    spi sd_spi(
        .clk(b_clk),
        .cpu_en(spia_en),
        .din(cpu_data_out),
        .dout(spia_data_out),
        .cpu_write,
        .addr,

        .mosi(spi_mosi),
        .miso(spi_miso),
        .sclk(spi_clk),
        .cs(spi_cs)
    );

    spi flash_spi(
        .clk(b_clk),
        .cpu_en(spib_en),
        .din(cpu_data_out),
        .dout(spib_data_out),
        .cpu_write,
        .addr,

        .mosi(flash_spi_mosi),
        .miso(flash_spi_miso),
        .sclk(flash_spi_clk),
        .cs(flash_spi_cs)
    );


    sdram i_sdram(
        .clk(b_clk),
        .cpu_en(sdram_en),
        .cpu_funct3,
        .cpu_write,
        .addr(addr[22:0]),
        .din(cpu_data_out),
        .dout(sdram_data_out),
        .ready(sdram_ready),

        .O_sdram_clk,
        .O_sdram_cke,
        .O_sdram_cs_n,
        .O_sdram_cas_n,
        .O_sdram_ras_n,
        .O_sdram_wen_n,
        .O_sdram_dqm,
        .O_sdram_addr,
        .O_sdram_ba,
        .IO_sdram_dq
    );

endmodule
