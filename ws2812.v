module ws2812_ctrl(
  input wire [23:0] rgb_color,
  input wire clk,
  input wire en_write,
  output reg [23:0] saved_color_out,
  output reg data
);

  reg [31:0] counter;
  reg [4:0] bit_sent;
  reg [1:0] state;
  reg [23:0] saved_color;
  reg [23:0] next_color;
  wire  [23:0] color = { rgb_color[15:8], rgb_color[23:16], rgb_color[7:0] };

  localparam ZERO_HIGH_T = (27 * 2 / 5) - 1;
  localparam ZERO_LOW_T = (27 * 85 / 100) - 1;
  localparam ONE_HIGH_T = (27 * 4 / 5) - 1;
  localparam ONE_LOW_T = (27 * 45 / 100) - 1;
  localparam RESET_T = (27_000_000 / 10) - 1;

  localparam STATE_SEND_HIGH = 0;
  localparam STATE_SEND_LOW = 1;
  localparam STATE_END = 2;

  initial begin
    counter <= RESET_T;
    bit_sent <= 0;
    state <= STATE_END;
    saved_color <= 24'd0;
    next_color <= 24'd0;
  end

  always @(posedge clk) begin
    saved_color_out <= saved_color;
    if (en_write) next_color <= color;
    case (state)
      STATE_SEND_HIGH: begin
        data <= 1;
        if (saved_color[23 - bit_sent]) begin
          if (counter >= ONE_HIGH_T) begin
            state <= STATE_SEND_LOW;
            data <= 0;
            counter <= 0;
          end else begin
            counter <= counter + 1;
          end
        end else begin
          if (counter >= ZERO_HIGH_T) begin
            state <= STATE_SEND_LOW;
            data <= 0;
            counter <= 0;
          end else begin
            counter <= counter + 1;
          end
        end
      end

      STATE_SEND_LOW: begin
        data <= 0;
        if (saved_color[23 - bit_sent]) begin
          if (counter >= ONE_LOW_T) begin
            state <= bit_sent == 5'd23 ? STATE_END : STATE_SEND_HIGH;
            bit_sent <= bit_sent + 1;
            counter <= 0;
          end else begin
            counter <= counter + 1;
          end
        end else begin
          if (counter >= ZERO_LOW_T) begin
            state <= bit_sent == 5'd23 ? STATE_END : STATE_SEND_HIGH;
            bit_sent <= bit_sent + 1;
            counter <= 0;
          end else begin
            counter <= counter + 1;
          end
        end
      end

      STATE_END: begin
        if (counter >= RESET_T) begin
          bit_sent <= 0;
          state <= STATE_SEND_HIGH;
          counter <= 0;
          saved_color <= next_color;
        end else if (counter < RESET_T) begin
          counter <= counter + 1;
        end
      end
    endcase
  end

endmodule
