module divider(
  input  wire [31:0] a,
  input  wire [31:0] b,
  input  wire [2:0]  mode,
  input  wire        clk,
  input  wire        rst,  
  output reg  [31:0] out,
  output reg         rdy
);

  localparam STATE_INIT      = 3'd0;
  localparam STATE_SHIFT_ADD = 3'd1;
  localparam STATE_SET_BIT   = 3'd2;
  localparam STATE_CHECK     = 3'd3;
  localparam STATE_END       = 3'd4;

  reg [2:0]  state;
  reg [64:0] AQ;
  reg [5:0]  N;
  reg [31:0] M;
  reg        quot_neg;
  reg        rem_neg;

  wire is_signed = ~mode[0];
  wire is_rem    =  mode[1];

  wire [31:0] a_abs = (is_signed && a[31]) ? (~a + 32'd1) : a;
  wire [31:0] b_abs = (is_signed && b[31]) ? (~b + 32'd1) : b;

  wire [64:0] AQ_shifted = AQ << 1;

  always @(posedge clk) begin
    if (rst) begin
      state <= STATE_INIT;
      rdy   <= 1'b0;
    end else begin
      case (state)
        STATE_INIT: begin
          if (b == 32'd0) begin
            out   <= is_rem ? a : 32'hFFFF_FFFF;
            rdy   <= 1'b1;
            state <= STATE_END;
          end else if (is_signed && (a == 32'h8000_0000) && (b == 32'hFFFF_FFFF)) begin
            out   <= is_rem ? 32'd0 : 32'h8000_0000;
            rdy   <= 1'b1;
            state <= STATE_END;
          end else begin
            N         <= 6'd32;
            AQ[64:32] <= 32'd0;
            AQ[31:0]  <= a_abs;
            M         <= b_abs;
            quot_neg  <= is_signed && (a[31] ^ b[31]);
            rem_neg   <= is_signed && a[31];
            state     <= STATE_SHIFT_ADD;
          end
        end

        STATE_SHIFT_ADD: begin
          if (AQ[64]) begin
            AQ <= {AQ_shifted[64:32] + {1'b0, M}, AQ_shifted[31:0]};
          end else begin
            AQ <= {AQ_shifted[64:32] - {1'b0, M}, AQ_shifted[31:0]};
          end
          state <= STATE_SET_BIT;
        end

        STATE_SET_BIT: begin
          AQ[0] <= ~AQ[64];
          N     <= N - 6'd1;
          state <= STATE_CHECK;
        end

        STATE_CHECK: begin
          if (N != 6'd0) begin
            state <= STATE_SHIFT_ADD;
          end else begin
            if (AQ[64]) 
              AQ[64:32] <= AQ[64:32] + {1'b0, M};
            state <= STATE_END;
          end
        end

        STATE_END: begin
          if (!rdy) begin
            if (is_rem)
              out <= rem_neg  ? (~AQ[64:32] + 32'd1) : AQ[64:32];
            else
              out <= quot_neg ? (~AQ[31:0]  + 32'd1) : AQ[31:0];
            rdy <= 1'b1;
          end
        end
      endcase
    end
  end

endmodule
