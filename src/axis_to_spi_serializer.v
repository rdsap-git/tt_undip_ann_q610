`timescale 1ns / 1ps

// =============================================================
// axis_to_spi_serializer_v2.v
// PATCH atas axis_to_spi_serializer.v: menambahkan proteksi CS_N
// setara ST_DONE milik spi_to_axis_deserializer.v.
//
// TEMUAN YANG DIPERBAIKI (lihat spi_findings.md Fase 3, Langkah 3
// verifikasi): versi asli langsung masuk ST_SHIFT begitu cs_n_active
// terdeteksi, TANPA peduli apakah CS_N itu benar2 "baru saja ditarik
// turun oleh host utk mulai baca", atau cuma kebetulan masih rendah
// sisa dari fase tulis sebelumnya. Akibatnya: kalau host lalai
// menaikkan CS_N segera setelah frame ber-tlast, SATU pulsa SCLK
// "liar" saja sudah cukup menggeser hasil secara prematur.
//
// PERBAIKAN: tambah 1 bit register `seen_release` yang menandai
// "CS_N sudah pernah terlihat TINGGI (dilepas) sejak data terakhir
// di-latch dari ANN". Transisi ST_WAIT->ST_SHIFT sekarang
// mensyaratkan KEDUANYA: cs_n_active (CS_N rendah) DAN seen_release
// sudah 1 -- meniru filosofi ST_DONE: perlu siklus lepas+tarik CS_N
// yang GENUINE, bukan cuma "kebetulan rendah".
//
// Perilaku utk protokol yang BENAR (CS_N dinaikkan segera setelah
// tlast, sesuai register_map_spi.md) TIDAK BERUBAH SAMA SEKALI --
// patch ini murni menutup jalur hazard, tidak mengubah timing jalur
// normal (dibuktikan lewat tb_spi_protocol.sv Fase 1, tetap 19/19).
// =============================================================
module axis_to_spi_serializer #(
    parameter DATA_WIDTH = 16
)(
    input  wire                  clk,
    input  wire                  rst_n,
    
    // Antarmuka SPI Fisik
    input  wire                  spi_cs_n,
    input  wire                  spi_sclk,
    output wire                  spi_miso,
    
    // Antarmuka AXI4-Stream Slave
    input  wire [DATA_WIDTH-1:0] s_axis_tdata,
    input  wire                  s_axis_tvalid,
    output reg                   s_axis_tready,
    input  wire                  s_axis_tlast
);

    // 1. SINKRONISASI DOMAIN CLOCK
    reg [1:0] sclk_sync;
    reg [1:0] cs_n_sync;
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sclk_sync <= 2'b00;
            cs_n_sync <= 2'b11; // Active low, default 1
        end else begin
            sclk_sync <= {sclk_sync[0], spi_sclk};
            cs_n_sync <= {cs_n_sync[0], spi_cs_n};
        end
    end
    
    wire sclk_falling = (sclk_sync[1] == 1'b1) && (sclk_sync[0] == 1'b0);
    wire cs_n_active  = ~cs_n_sync[1];

    // 2. FINITE STATE MACHINE
    localparam ST_IDLE  = 2'd0;
    localparam ST_WAIT  = 2'd1; // Menunggu Master melepas LALU menarik CS_N (genuine)
    localparam ST_SHIFT = 2'd2;
    
    reg [1:0]  state;
    reg [15:0] shift_reg;
    reg [4:0]  bit_cnt;
    reg        seen_release; // BARU: CS_N sudah pernah tinggi sejak data di-latch?

    // Output MISO terus-menerus memancarkan MSB saat CS aktif
    assign spi_miso = (cs_n_active && (state == ST_SHIFT || state == ST_WAIT)) ? shift_reg[15] : 1'b0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            s_axis_tready <= 1'b0;
            shift_reg     <= 16'd0;
            bit_cnt       <= 5'd0;
            seen_release  <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: begin
                    s_axis_tready <= 1'b1; // Siap menerima data dari ANN
                    if (s_axis_tvalid && s_axis_tready) begin
                        shift_reg     <= s_axis_tdata;
                        s_axis_tready <= 1'b0; // Tahan aliran AXI
                        bit_cnt       <= 5'd16;
                        // Kalau CS_N SUDAH tinggi saat data ini di-latch (kasus
                        // NORMAL: host sudah menaikkan CS_N sejak fase tulis),
                        // syarat "release" langsung terpenuhi -- tidak ada delay
                        // tambahan utk protokol yang benar. Kalau CS_N MASIH
                        // rendah saat ini (skenario hazard), syarat belum
                        // terpenuhi, harus menunggu CS_N benar2 naik dulu.
                        seen_release  <= ~cs_n_active;
                        state         <= ST_WAIT; // Sabar menunggu Master
                    end
                end
                
                ST_WAIT: begin
                    // Catat kalau CS_N terlihat tinggi (dilepas) -- menandai
                    // bahwa transisi rendah BERIKUTNYA adalah niat baca yang
                    // genuine, bukan sisa aktivitas dari fase tulis sebelumnya.
                    if (!cs_n_active) begin
                        seen_release <= 1'b1;
                    end
                    // Hanya masuk ST_SHIFT kalau CS_N rendah DAN sudah pernah
                    // terlihat tinggi sejak data ini di-latch.
                    if (cs_n_active && seen_release) begin
                        state <= ST_SHIFT;
                    end
                end
                
                ST_SHIFT: begin
                    if (!cs_n_active) begin
                        state <= ST_IDLE; // Master selesai membaca
                    end else if (sclk_falling) begin
                        shift_reg <= {shift_reg[14:0], 1'b0}; // Geser MSB
                        bit_cnt   <= bit_cnt - 5'd1;
                        
                        if (bit_cnt == 5'd1) begin
                            state <= ST_IDLE; // Transmisi 16 bit selesai
                        end
                    end
                end
                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule