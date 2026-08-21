`timescale 1ns / 1ps

module af #(
    parameter WIDTH = 16
)(
    input  wire              clk,
    input  wire              rst_n,
    input  wire              en,
    input  wire              clr,
    input  wire [WIDTH-1:0]  din,
    output reg  [WIDTH-1:0]  dout
);

    wire saturation;
    wire [7:0] addr;
    reg  [WIDTH-1:0] dout_next;

    // Deteksi batas jenuh Q6.10
    assign saturation = ~&din[15:13] & |din[15:13];
    assign addr = ~saturation ? din[13:6] : (din[15] ? 8'h80 : 8'h7F);

    // Peta ROM Berbasis Case Murni
    always @(*) begin
        case (addr)
            // Sisi Positif (x = 0 hingga 7,9)
            8'h00: dout_next = 16'h0200; 8'h01: dout_next = 16'h020F; 8'h02: dout_next = 16'h021F; 8'h03: dout_next = 16'h022E;
            8'h04: dout_next = 16'h023D; 8'h05: dout_next = 16'h024C; 8'h06: dout_next = 16'h025A; 8'h07: dout_next = 16'h0269;
            8'h08: dout_next = 16'h0277; 8'h09: dout_next = 16'h0284; 8'h0A: dout_next = 16'h0291; 8'h0B: dout_next = 16'h029E;
            8'h0C: dout_next = 16'h02AA; 8'h0D: dout_next = 16'h02B6; 8'h0E: dout_next = 16'h02C1; 8'h0F: dout_next = 16'h02CC;
            8'h10: dout_next = 16'h02D6; 8'h11: dout_next = 16'h02E0; 8'h12: dout_next = 16'h02E9; 8'h13: dout_next = 16'h02F2;
            8'h14: dout_next = 16'h02FA; 8'h15: dout_next = 16'h0302; 8'h16: dout_next = 16'h030A; 8'h17: dout_next = 16'h0311;
            8'h18: dout_next = 16'h0317; 8'h19: dout_next = 16'h031D; 8'h1A: dout_next = 16'h0323; 8'h1B: dout_next = 16'h0328;
            8'h1C: dout_next = 16'h032E; 8'h1D: dout_next = 16'h0332; 8'h1E: dout_next = 16'h0337; 8'h1F: dout_next = 16'h033B;
            8'h20: dout_next = 16'h033F; 8'h21: dout_next = 16'h0343; 8'h22: dout_next = 16'h0347; 8'h23: dout_next = 16'h034A;
            8'h24: dout_next = 16'h034D; 8'h25: dout_next = 16'h0350; 8'h26: dout_next = 16'h0353; 8'h27: dout_next = 16'h0356;
            8'h28: dout_next = 16'h0358; 8'h29: dout_next = 16'h035A; 8'h2A: dout_next = 16'h035D; 8'h2B: dout_next = 16'h035E;
            8'h2C: dout_next = 16'h0360; 8'h2D: dout_next = 16'h0362; 8'h2E: dout_next = 16'h0364; 8'h2F: dout_next = 16'h0365;
            8'h30: dout_next = 16'h0367; 8'h31: dout_next = 16'h0368; 8'h32: dout_next = 16'h036A; 8'h33: dout_next = 16'h036B;
            8'h34: dout_next = 16'h036C; 8'h35: dout_next = 16'h036D; 8'h36: dout_next = 16'h036E; 8'h37: dout_next = 16'h036F;
            8'h38: dout_next = 16'h0370; 8'h39: dout_next = 16'h0371; 8'h3A: dout_next = 16'h0372; 8'h3B: dout_next = 16'h0373;
            8'h3C: dout_next = 16'h0374; 8'h3D: dout_next = 16'h0375; 8'h3E: dout_next = 16'h0375; 8'h3F: dout_next = 16'h0376;
            8'h40: dout_next = 16'h0377; 8'h41: dout_next = 16'h0378; 8'h42: dout_next = 16'h0378; 8'h43: dout_next = 16'h0379;
            8'h44: dout_next = 16'h037A; 8'h45: dout_next = 16'h037A; 8'h46: dout_next = 16'h037B; 8'h47: dout_next = 16'h037B;
            8'h48: dout_next = 16'h037C; 8'h49: dout_next = 16'h037C; 8'h4A: dout_next = 16'h037D; 8'h4B: dout_next = 16'h037D;
            8'h4C: dout_next = 16'h037E; 8'h4D: dout_next = 16'h037E; 8'h4E: dout_next = 16'h037F; 8'h4F: dout_next = 16'h037F;
            8'h50: dout_next = 16'h0380; 8'h51: dout_next = 16'h0380; 8'h52: dout_next = 16'h0381; 8'h53: dout_next = 16'h0381;
            8'h54: dout_next = 16'h0382; 8'h55: dout_next = 16'h0382; 8'h56: dout_next = 16'h0383; 8'h57: dout_next = 16'h0383;
            8'h58: dout_next = 16'h0384; 8'h59: dout_next = 16'h0384; 8'h5A: dout_next = 16'h0385; 8'h5B: dout_next = 16'h0385;
            8'h5C: dout_next = 16'h0386; 8'h5D: dout_next = 16'h0386; 8'h5E: dout_next = 16'h0387; 8'h5F: dout_next = 16'h0387;
            8'h60: dout_next = 16'h0388; 8'h61: dout_next = 16'h0388; 8'h62: dout_next = 16'h0389; 8'h63: dout_next = 16'h0389;
            8'h64: dout_next = 16'h038A; 8'h65: dout_next = 16'h038A; 8'h66: dout_next = 16'h038A; 8'h67: dout_next = 16'h038B;
            8'h68: dout_next = 16'h038B; 8'h69: dout_next = 16'h038C; 8'h6A: dout_next = 16'h038C; 8'h6B: dout_next = 16'h038D;
            8'h6C: dout_next = 16'h038D; 8'h6D: dout_next = 16'h038E; 8'h6E: dout_next = 16'h038E; 8'h6F: dout_next = 16'h038F;
            8'h70: dout_next = 16'h038F; 8'h71: dout_next = 16'h0390; 8'h72: dout_next = 16'h0390; 8'h73: dout_next = 16'h0391;
            8'h74: dout_next = 16'h0391; 8'h75: dout_next = 16'h0392; 8'h76: dout_next = 16'h0392; 8'h77: dout_next = 16'h0393;
            8'h78: dout_next = 16'h0393; 8'h79: dout_next = 16'h0394; 8'h7A: dout_next = 16'h0394; 8'h7B: dout_next = 16'h0395;
            8'h7C: dout_next = 16'h0395; 8'h7D: dout_next = 16'h0396; 8'h7E: dout_next = 16'h0396; 8'h7F: dout_next = 16'h03FF;

            // Sisi Negatif (x = -8,0 hingga -0,06)
            8'h80: dout_next = 16'h0000; 8'h81: dout_next = 16'h0069; 8'h82: dout_next = 16'h0069; 8'h83: dout_next = 16'h006A;
            8'h84: dout_next = 16'h006A; 8'h85: dout_next = 16'h006B; 8'h86: dout_next = 16'h006B; 8'h87: dout_next = 16'h006C;
            8'h88: dout_next = 16'h006C; 8'h89: dout_next = 16'h006D; 8'h8A: dout_next = 16'h006D; 8'h8B: dout_next = 16'h006E;
            8'h8C: dout_next = 16'h006E; 8'h8D: dout_next = 16'h006F; 8'h8E: dout_next = 16'h006F; 8'h8F: dout_next = 16'h0070;
            8'h90: dout_next = 16'h0070; 8'h91: dout_next = 16'h0071; 8'h92: dout_next = 16'h0071; 8'h93: dout_next = 16'h0072;
            8'h94: dout_next = 16'h0072; 8'h95: dout_next = 16'h0073; 8'h96: dout_next = 16'h0073; 8'h97: dout_next = 16'h0074;
            8'h98: dout_next = 16'h0074; 8'h99: dout_next = 16'h0075; 8'h9A: dout_next = 16'h0075; 8'h9B: dout_next = 16'h0075;
            8'h9C: dout_next = 16'h0076; 8'h9D: dout_next = 16'h0076; 8'h9E: dout_next = 16'h0077; 8'h9F: dout_next = 16'h0077;
            8'hA0: dout_next = 16'h0078; 8'hA1: dout_next = 16'h0078; 8'hA2: dout_next = 16'h0079; 8'hA3: dout_next = 16'h0079;
            8'hA4: dout_next = 16'h007A; 8'hA5: dout_next = 16'h007A; 8'hA6: dout_next = 16'h007B; 8'hA7: dout_next = 16'h007B;
            8'hA8: dout_next = 16'h007C; 8'hA9: dout_next = 16'h007C; 8'hAA: dout_next = 16'h007D; 8'hAB: dout_next = 16'h007D;
            8'hAC: dout_next = 16'h007E; 8'hAD: dout_next = 16'h007E; 8'hAE: dout_next = 16'h007F; 8'hAF: dout_next = 16'h007F;
            8'hB0: dout_next = 16'h0080; 8'hB1: dout_next = 16'h0080; 8'hB2: dout_next = 16'h0081; 8'hB3: dout_next = 16'h0081;
            8'hB4: dout_next = 16'h0082; 8'hB5: dout_next = 16'h0082; 8'hB6: dout_next = 16'h0083; 8'hB7: dout_next = 16'h0083;
            8'hB8: dout_next = 16'h0084; 8'hB9: dout_next = 16'h0084; 8'hBA: dout_next = 16'h0085; 8'hBB: dout_next = 16'h0085;
            8'hBC: dout_next = 16'h0086; 8'hBD: dout_next = 16'h0086; 8'hBE: dout_next = 16'h0087; 8'hBF: dout_next = 16'h0088;
            8'hC0: dout_next = 16'h0089; 8'hC1: dout_next = 16'h008A; 8'hC2: dout_next = 16'h008A; 8'hC3: dout_next = 16'h008B;
            8'hC4: dout_next = 16'h008C; 8'hC5: dout_next = 16'h008D; 8'hC6: dout_next = 16'h008E; 8'hC7: dout_next = 16'h008F;
            8'hC8: dout_next = 16'h0090; 8'hC9: dout_next = 16'h0091; 8'hCA: dout_next = 16'h0092; 8'hCB: dout_next = 16'h0093;
            8'hCC: dout_next = 16'h0095; 8'hCD: dout_next = 16'h0096; 8'hCE: dout_next = 16'h0097; 8'hCF: dout_next = 16'h0099;
            8'hD0: dout_next = 16'h009B; 8'hD1: dout_next = 16'h009D; 8'hD2: dout_next = 16'h009F; 8'hD3: dout_next = 16'h00A1;
            8'hD4: dout_next = 16'h00A2; 8'hD5: dout_next = 16'h00A4; 8'hD6: dout_next = 16'h00A6; 8'hD7: dout_next = 16'h00A9;
            8'hD8: dout_next = 16'h00AB; 8'hD9: dout_next = 16'h00AD; 8'hDA: dout_next = 16'h00B0; 8'hDB: dout_next = 16'h00B2;
            8'hDC: dout_next = 16'h00B5; 8'hDD: dout_next = 16'h00B8; 8'hDE: dout_next = 16'h00BB; 8'hDF: dout_next = 16'h00BE;
            8'hE0: dout_next = 16'h00C1; 8'hE1: dout_next = 16'h00C4; 8'hE2: dout_next = 16'h00C8; 8'hE3: dout_next = 16'h00CB;
            8'hE4: dout_next = 16'h00CF; 8'hE5: dout_next = 16'h00D3; 8'hE6: dout_next = 16'h00D7; 8'hE7: dout_next = 16'h00DB;
            8'hE8: dout_next = 16'h00DF; 8'hE9: dout_next = 16'h00E4; 8'hEA: dout_next = 16'h00E9; 8'hEB: dout_next = 16'h00EE;
            8'hEC: dout_next = 16'h00F3; 8'hED: dout_next = 16'h00F8; 8'hEE: dout_next = 16'h00FD; 8'hEF: dout_next = 16'h0103;
            8'hF0: dout_next = 16'h0109; 8'hF1: dout_next = 16'h010F; 8'hF2: dout_next = 16'h0115; 8'hF3: dout_next = 16'h011C;
            8'hF4: dout_next = 16'h0122; 8'hF5: dout_next = 16'h0129; 8'hF6: dout_next = 16'h0130; 8'hF7: dout_next = 16'h0138;
            8'hF8: dout_next = 16'h013F; 8'hF9: dout_next = 16'h0147; 8'hFA: dout_next = 16'h014F; 8'hFB: dout_next = 16'h0158;
            8'hFC: dout_next = 16'h0160; 8'hFD: dout_next = 16'h0169; 8'hFE: dout_next = 16'h0172; 8'hFF: dout_next = 16'h01F0;
            default: dout_next = 16'h0000;
        endcase
    end

    // Sequential Output Register
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) dout <= {WIDTH{1'b0}};
        else if (clr) dout <= {WIDTH{1'b0}};
        else if (en)  dout <= dout_next;
    end

endmodule