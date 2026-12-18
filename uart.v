module uart(
  input wire clk,
  
  input wire write,
  input wire [7:0] din,
  input wire [31:0] addr,
  output reg [31:0] dout,
  input wire en,

  input wire rx,
  output reg tx
);

  reg [7:0] tx_buffer [7:0];
  localparam baud = 115200;
  localparam target = 27_000_000 / baud - 1;
  localparam target_rx = 27_000_000 / (2 * baud) - 1;
  reg [31:0] tx_counter;
  reg [1:0] tx_state;
  reg [2:0] tx_bit_count;
  reg [2:0] tx_last_sent;
  reg [2:0] tx_last_write;
  reg en_prev;

  reg [2:0] rx_state;
  reg [31:0] rx_counter;
  reg [7:0] rx_buffer [7:0];
  reg [2:0] rx_last_recv;
  reg [2:0] rx_last_read;
  reg [2:0] rx_bit_count;

  wire full = tx_last_write + 3'd1 == tx_last_sent;
  wire available = rx_last_read != rx_last_recv;

  localparam SEND_START = 0;
  localparam STATE_SEND_BIT = 1;
  localparam STATE_END = 2;
  localparam IDLE = 3;

  initial begin
    tx_counter = 27_000_000;
    tx_state = IDLE;
    tx  = 1;
    tx_bit_count = 0;
    tx_last_sent = 0;
    tx_last_write = 0;
    en_prev = 0;
    rx_state = IDLE;
    rx_counter = 0;
    rx_last_read =0;
    rx_last_recv = 0;
  end

  always @(posedge clk) begin
    case (tx_state)
      IDLE: begin
        if (tx_last_sent != tx_last_write) begin
          tx_last_sent <= tx_last_sent + 3'd1;
          tx_state <= SEND_START;
          tx <= 0;
          tx_counter <= 0;
        end
      end

      SEND_START: begin
        if (tx_counter >= target) begin
          tx <= tx_buffer[tx_last_sent][0];
          tx_state <= STATE_SEND_BIT;
          tx_counter <= 0;
          tx_bit_count <= 0;
        end else begin
          tx_counter <= tx_counter + 1;
        end
      end

      STATE_SEND_BIT: begin
        if (tx_counter >= target) begin
          tx_bit_count <= tx_bit_count + 1;
          tx_counter <= 0;
          tx_state <= tx_bit_count == 7 ? STATE_END : STATE_SEND_BIT;
          tx <= tx_bit_count == 7 ? 1'b1 : tx_buffer[tx_last_sent][tx_bit_count + 1];
        end else begin
          tx_counter <= tx_counter + 1;
        end
      end

      STATE_END: begin
        if (tx_counter >= target) begin
          tx_counter <= 0;
          tx_state <= IDLE;
          tx <= 1;
        end else begin
          tx_counter <= tx_counter + 1;
        end
      end
    endcase
  end

  wire en_pulse = en  && !en_prev;

  always @(posedge clk) begin
    case (rx_state)
      IDLE: begin
        if (rx == 1'b0) begin
          rx_state <= SEND_START;
          rx_counter <= 0;
        end
      end

      SEND_START: begin
        if (rx_counter >= target) begin
          rx_state <= STATE_SEND_BIT;
          rx_counter <= 0;
          rx_bit_count <= 0;
        end else begin
          if (rx != 1'd0) begin
            rx_state <= IDLE;
          end else rx_counter <= rx_counter + 1;
        end
      end

      STATE_SEND_BIT: begin
        if (rx_counter >= target) begin
          rx_bit_count <= rx_bit_count + 1;
          rx_counter <= 0;
          rx_state <= rx_bit_count == 3'd7 ? STATE_END : STATE_SEND_BIT;
        end else if (rx_counter == target_rx) begin
          rx_buffer[rx_last_recv][rx_bit_count] <= rx;
          rx_counter <= rx_counter + 1;
        end else begin
          rx_counter <= rx_counter + 1;
        end
      end

      STATE_END: begin
        if (rx_counter >= target) begin
          rx_last_recv <= rx_last_recv + 3'd1;
          rx_counter <= 0;
          rx_bit_count <= 0;
          rx_state <= IDLE;
        end else if (rx_counter == target_rx) begin
          if (rx != 1'd1) begin
            rx_counter <= 0;
            rx_state <= IDLE;
          end else rx_counter <= rx_counter + 1;
        end else begin
          rx_counter <= rx_counter + 1;
        end
      end
    endcase
  end

  always @(posedge clk) begin
    en_prev <= en ;
    if (en_pulse & write & !full) begin
      tx_last_write <= tx_last_write + 3'd1;
      tx_buffer[tx_last_write + 3'd1] <= din;
    end
    if (en_pulse & !write) begin
      case (addr)
        32'h00002010: begin
          dout <= {24'd0, rx_buffer[rx_last_read]};
          rx_last_read <= rx_last_read + 3'd1;
        end
        32'h00002011: begin
          dout <= {16'd0, 6'd0, available, full, 8'd0};
        end
        default: dout <= 32'd0;
      endcase
    end
  end

endmodule
