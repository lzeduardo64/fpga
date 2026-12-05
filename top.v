module top (
    input wire b_clk,       
    output wire tmds_clk_p,
    output wire tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n,
    output wire [5:0] leds
);

    wire rst;
    assign rst = 0;

    bus cpu_bus(
        .clk(b_clk),
        .rst,
        .leds,
        .tmds_clk_p,
        .tmds_clk_n,
        .tmds_d_p,
        .tmds_d_n
    );

endmodule
