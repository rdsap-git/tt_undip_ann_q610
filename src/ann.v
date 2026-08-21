`timescale 1ns / 1ps

module ann #(
    parameter WIDTH        = 16,
    parameter FRAC_BIT     = 10,
    parameter MAX_IN       = 4,
    parameter WEIGHT_WIDTH = 8,
    parameter WEIGHT_FRAC  = 4
)(
    input  wire clk, rst_n, en, clr,
    input  wire [2:0] num_inputs,

    input  wire signed [WIDTH-1:0] in0, in1, in2, in3,

    input  wire signed [WEIGHT_WIDTH-1:0] w_h0,  w_h1,  w_h2,  w_h3,  w_h4,
    input  wire signed [WEIGHT_WIDTH-1:0] w_h5,  w_h6,  w_h7,  w_h8,  w_h9,
    input  wire signed [WEIGHT_WIDTH-1:0] w_h10, w_h11, w_h12, w_h13, w_h14,
    input  wire signed [WEIGHT_WIDTH-1:0] w_h15, w_h16, w_h17, w_h18, w_h19,

    input  wire signed [WEIGHT_WIDTH-1:0] bias0, bias1, bias2, bias3, bias4,

    input  wire signed [WEIGHT_WIDTH-1:0] pe1000, pe1001, pe1002, pe1003, pe1004,

    input  wire signed [WEIGHT_WIDTH-1:0] bbias0,

    output reg signed [WIDTH-1:0] final_out,
    output wire done
);

    wire signed [WIDTH-1:0] arr_a [0:MAX_IN-1];
    assign arr_a[0]=in0; assign arr_a[1]=in1; assign arr_a[2]=in2; assign arr_a[3]=in3;

    wire signed [WEIGHT_WIDTH-1:0] arr_b_hidden [0:MAX_IN-1][0:4];
    assign arr_b_hidden[0][0]=w_h0;  assign arr_b_hidden[0][1]=w_h1;  assign arr_b_hidden[0][2]=w_h2;  assign arr_b_hidden[0][3]=w_h3;  assign arr_b_hidden[0][4]=w_h4;
    assign arr_b_hidden[1][0]=w_h5;  assign arr_b_hidden[1][1]=w_h6;  assign arr_b_hidden[1][2]=w_h7;  assign arr_b_hidden[1][3]=w_h8;  assign arr_b_hidden[1][4]=w_h9;
    assign arr_b_hidden[2][0]=w_h10; assign arr_b_hidden[2][1]=w_h11; assign arr_b_hidden[2][2]=w_h12; assign arr_b_hidden[2][3]=w_h13; assign arr_b_hidden[2][4]=w_h14;
    assign arr_b_hidden[3][0]=w_h15; assign arr_b_hidden[3][1]=w_h16; assign arr_b_hidden[3][2]=w_h17; assign arr_b_hidden[3][3]=w_h18; assign arr_b_hidden[3][4]=w_h19;

    wire signed [WEIGHT_WIDTH-1:0] arr_bias_hidden [0:4];
    assign arr_bias_hidden[0]=bias0; assign arr_bias_hidden[1]=bias1; assign arr_bias_hidden[2]=bias2; assign arr_bias_hidden[3]=bias3; assign arr_bias_hidden[4]=bias4;

    wire signed [WEIGHT_WIDTH-1:0] arr_b_out [0:4];
    assign arr_b_out[0]=pe1000; assign arr_b_out[1]=pe1001; assign arr_b_out[2]=pe1002;
    assign arr_b_out[3]=pe1003; assign arr_b_out[4]=pe1004;

    // =========================================================
    // FSM -- tambah ST_BIAS_WT (pipeline drain) dibanding versi
    // kombinasional sebelumnya. Urutan per neuron:
    //   MAC (0..mac_limit-1) -> BIAS -> BIAS_WT -> AF_TRIGGER -> AF_CAPTURE
    // =========================================================
    localparam ST_IDLE        = 3'd0;
    localparam ST_MAC         = 3'd1;
    localparam ST_BIAS        = 3'd2;
    localparam ST_BIAS_WT     = 3'd3;
    localparam ST_AF_TRIGGER  = 3'd4;
    localparam ST_AF_CAPTURE  = 3'd5;
    localparam ST_DONE        = 3'd6;

    reg [2:0] state, next_state;
    reg [2:0] mac_idx;
    reg [2:0] neuron_idx;
    reg clr_pe, add_bias_sel;
    reg valid_r;

    integer idx;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)        valid_r <= 1'b0;
        else if (clr)      valid_r <= 1'b0;
        else               valid_r <= (state == ST_DONE && en);
    end
    assign done = valid_r;

    wire [2:0] eff_num_in = (num_inputs == 0) ? 3'd1 :
                            (num_inputs > MAX_IN) ? MAX_IN[2:0] : num_inputs;

    wire is_output_neuron = (neuron_idx == 3'd5);
    wire [2:0] mac_limit   = is_output_neuron ? 3'd5 : eff_num_in;

    wire [2:0] neuron_col_safe = is_output_neuron ? 3'd0 : neuron_idx;
    wire [1:0] mac_idx_hidden_safe = mac_idx[1:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            mac_idx <= 3'd0;
            neuron_idx <= 3'd0;
        end else if (clr) begin
            state <= ST_IDLE;
            mac_idx <= 3'd0;
            neuron_idx <= 3'd0;
        end else if (en) begin
            state <= next_state;

            if (state == ST_MAC) begin
                if (mac_idx == mac_limit - 3'd1) mac_idx <= 3'd0;
                else mac_idx <= mac_idx + 3'd1;
            end else if (state == ST_AF_CAPTURE) begin
                mac_idx <= 3'd0;
                if (neuron_idx == 3'd5) neuron_idx <= 3'd0;
                else neuron_idx <= neuron_idx + 3'd1;
            end
        end
    end

    always @(*) begin
        next_state = state;
        clr_pe = 1'b0;
        add_bias_sel = 1'b0;

        case (state)
            ST_IDLE: begin
                clr_pe = 1'b1;
                if (en && !clr) next_state = ST_MAC;
            end
            ST_MAC: begin
                if (mac_idx == mac_limit - 3'd1) next_state = ST_BIAS;
            end
            ST_BIAS: begin
                add_bias_sel = 1'b1;
                next_state = ST_BIAS_WT;
            end
            ST_BIAS_WT: begin
                next_state = ST_AF_TRIGGER;
            end
            ST_AF_TRIGGER: begin
                next_state = ST_AF_CAPTURE;
            end
            ST_AF_CAPTURE: begin
                clr_pe = 1'b1;
                if (neuron_idx == 3'd5) next_state = ST_DONE;
                else next_state = ST_MAC;
            end
            ST_DONE: begin
                next_state = ST_IDLE;
            end
            default: next_state = ST_IDLE;
        endcase
    end

    // =========================================================
    // DATAPATH: 1 PE + 1 AF DIPAKAI BERGANTIAN (tidak berubah dari Opsi B)
    // =========================================================
    reg signed [WIDTH-1:0] hidden_af_reg [0:4];

    wire signed [WEIGHT_WIDTH-1:0] w_in_shared =
        add_bias_sel ? (is_output_neuron ? bbias0 : arr_bias_hidden[neuron_col_safe]) :
                       (is_output_neuron ? arr_b_out[mac_idx] : arr_b_hidden[mac_idx_hidden_safe][neuron_col_safe]);

    wire signed [WIDTH-1:0] a_in_shared =
        add_bias_sel ? {WIDTH{1'b0}} :
                       (is_output_neuron ? hidden_af_reg[mac_idx] : arr_a[mac_idx_hidden_safe]);

    // pe.v sekarang pipeline: hanya perlu en di siklus MAC/BIAS (memasukkan
    // operasi baru ke Stage-1). Stage-2 pipeline internal pe.v mengalir
    // sendiri lewat en_reg, tidak perlu en eksternal selama ST_BIAS_WT.
    wire pe_en_shared = (state == ST_MAC || state == ST_BIAS) && en;

    wire signed [WIDTH-1:0] shared_acc;
    wire signed [WIDTH-1:0] af_dout;

    pe #(.ACT_WIDTH(WIDTH), .ACT_FRAC(FRAC_BIT), .WEIGHT_WIDTH(WEIGHT_WIDTH), .WEIGHT_FRAC(WEIGHT_FRAC)) PE_SHARED (
        .clk(clk), .rst_n(rst_n), .en(pe_en_shared), .clr_acc(clr_pe),
        .add_bias(add_bias_sel), .a_in(a_in_shared), .w_in(w_in_shared), .acc_out(shared_acc)
    );

    af #(.WIDTH(WIDTH)) AF_SHARED (
        .clk(clk), .rst_n(rst_n), .en(state == ST_AF_TRIGGER && en), .clr(clr),
        .din(shared_acc), .dout(af_dout)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (idx = 0; idx < 5; idx = idx + 1) hidden_af_reg[idx] <= {WIDTH{1'b0}};
        end else if (clr) begin
            for (idx = 0; idx < 5; idx = idx + 1) hidden_af_reg[idx] <= {WIDTH{1'b0}};
        end else if (en && state == ST_AF_CAPTURE && !is_output_neuron) begin
            hidden_af_reg[neuron_idx] <= af_dout;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            final_out <= {WIDTH{1'b0}};
        end else if (clr) begin
            final_out <= {WIDTH{1'b0}};
        end else if (en && state == ST_AF_CAPTURE && is_output_neuron) begin
            final_out <= af_dout;
        end
    end

endmodule