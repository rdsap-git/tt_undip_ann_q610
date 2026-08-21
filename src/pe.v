`timescale 1ns / 1ps

module pe #(
    parameter ACT_WIDTH    = 16,
    parameter ACT_FRAC     = 10,
    parameter WEIGHT_WIDTH = 8,
    parameter WEIGHT_FRAC  = 4
)(
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           en,
    input  wire                           clr_acc,
    input  wire                           add_bias,
    input  wire signed [ACT_WIDTH-1:0]    a_in,
    input  wire signed [WEIGHT_WIDTH-1:0] w_in,
    output reg  signed [ACT_WIDTH-1:0]    acc_out
);

    localparam SHIFT_MUL  = WEIGHT_FRAC;
    localparam SHIFT_BIAS = ACT_FRAC - WEIGHT_FRAC;

    wire signed [ACT_WIDTH-1:0] MAX_POS = {1'b0, {(ACT_WIDTH-1){1'b1}}};
    wire signed [ACT_WIDTH-1:0] MAX_NEG = {1'b1, {(ACT_WIDTH-1){1'b0}}};

    // =========================================================
    // STAGE 1: Perkalian + Saturasi Produk, dan penyejajaran bias
    // (kombinasional -> register).
    // =========================================================
    wire signed [ACT_WIDTH+WEIGHT_WIDTH-1:0] mult_res     = a_in * w_in;
    wire signed [ACT_WIDTH+WEIGHT_WIDTH-1:0] shifted_mult = mult_res >>> SHIFT_MUL;

    wire signed [ACT_WIDTH-1:0] mult_trunc = (shifted_mult > MAX_POS) ? MAX_POS :
                                             (shifted_mult < MAX_NEG) ? MAX_NEG :
                                             shifted_mult[ACT_WIDTH-1:0];

    wire signed [ACT_WIDTH-1:0] bias_aligned =
        {{(ACT_WIDTH-WEIGHT_WIDTH){w_in[WEIGHT_WIDTH-1]}}, w_in} <<< SHIFT_BIAS;

    reg signed [ACT_WIDTH-1:0] mult_trunc_reg;
    reg signed [ACT_WIDTH-1:0] bias_aligned_reg;
    reg                        add_bias_reg;
    reg                        en_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mult_trunc_reg   <= {ACT_WIDTH{1'b0}};
            bias_aligned_reg <= {ACT_WIDTH{1'b0}};
            add_bias_reg     <= 1'b0;
            en_reg           <= 1'b0;
        end else if (clr_acc) begin
            mult_trunc_reg   <= {ACT_WIDTH{1'b0}};
            bias_aligned_reg <= {ACT_WIDTH{1'b0}};
            add_bias_reg     <= 1'b0;
            en_reg           <= 1'b0;
        end else begin
            mult_trunc_reg   <= mult_trunc;
            bias_aligned_reg <= bias_aligned;
            add_bias_reg     <= add_bias;
            en_reg           <= en;
        end
    end

    // =========================================================
    // STAGE 2: Akumulasi + Saturasi Penjumlahan (kombinasional -> register)
    // =========================================================
    wire signed [ACT_WIDTH-1:0] add_operand = add_bias_reg ? bias_aligned_reg : mult_trunc_reg;

    wire signed [ACT_WIDTH:0] sum = acc_out + add_operand;

    wire pos_ovf = (~acc_out[ACT_WIDTH-1] & ~add_operand[ACT_WIDTH-1]) & sum[ACT_WIDTH-1];
    wire neg_ovf = (acc_out[ACT_WIDTH-1]  & add_operand[ACT_WIDTH-1])  & ~sum[ACT_WIDTH-1];

    wire signed [ACT_WIDTH-1:0] next_acc = pos_ovf ? MAX_POS :
                                           neg_ovf ? MAX_NEG :
                                           sum[ACT_WIDTH-1:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_out <= {ACT_WIDTH{1'b0}};
        end else if (clr_acc) begin
            acc_out <= {ACT_WIDTH{1'b0}};
        end else if (en_reg) begin
            acc_out <= next_acc;
        end
    end

endmodule