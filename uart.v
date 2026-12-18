module uart(
  input wire clk,
  
  input wire write,
  input wire [7:0] din,
  output reg [31:0] dout,
  input wire en,
  output reg tx
);

  reg [7:0] buffer [7:0];
  localparam baud = 115200;
  localparam target = 27_000_000 / baud - 1;
  reg [31:0] counter;
  reg [1:0] state;
  reg [2:0] bit_count;
  reg [2:0] last_sent;
  reg [2:0] last_write;
  reg en_prev;
  wire full = last_write + 3'd1 == last_sent;

  localparam SEND_START = 0;
  localparam STATE_SEND_BIT = 1;
  localparam STATE_END = 2;
  localparam IDLE = 3;

  initial begin
    counter = 27_000_000;
    state = IDLE;
    tx  = 1;
    bit_count = 0;
    last_sent = 0;
    last_write = 0;
    en_prev = 0;
  end

  always @(posedge clk) begin
    case (state)
      IDLE: begin
        if (last_sent != last_write) begin
          last_sent <= last_sent + 3'd1;
          state <= SEND_START;
          tx <= 0;
          counter <= 0;
        end
      end

      SEND_START: begin
        if (counter >= target) begin
          tx <= buffer[last_sent][0];
          state <= STATE_SEND_BIT;
          counter <= 0;
          bit_count <= 0;
        end else begin
          counter <= counter + 1;
        end
      end

      STATE_SEND_BIT: begin
        if (counter >= target) begin
          bit_count <= bit_count + 1;
          counter <= 0;
          state <= bit_count == 7 ? STATE_END : STATE_SEND_BIT;
          tx <= bit_count == 7 ? 1'b1 : buffer[last_sent][bit_count + 1];
        end else begin
          counter <= counter + 1;
        end
      end

      STATE_END: begin
        if (counter >= target) begin
          counter <= 0;
          state <= IDLE;
          tx <= 1;
        end else begin
          counter <= counter + 1;
        end
      end
    endcase
  end

  wire en_pulse = en && write && !en_prev;

  always @(posedge clk) begin
    en_prev <= en && write;
    if (en_pulse & !full) begin
      last_write <= last_write + 3'd1;
      buffer[last_write + 3'd1] <= din;
    end
    if (en) dout <= {30'd0, full};
  end

endmodule
