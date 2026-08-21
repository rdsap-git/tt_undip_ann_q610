`timescale 1ns / 1ps

// =============================================================
// tt_um_CHANGEME_ann_q610.v -- REVISI 2 (2026-08-21)
//
// Perubahan terhadap revisi sebelumnya:
//
// [Q1] ui_in[4:3] = mode select 2-bit, disinkronkan 2-FF (gaya sama
//      dengan sinkronisasi sinyal SPI lain di deserializer/serializer).
//      Menentukan arti uo_out[7:1]:
//        00 = NORMAL    : uo_out[0]=SPI MISO (spt sebelumnya),
//                         uo_out[7:1]=mirror 7 bit MSB hasil ANN
//                         TERAKHIR (lihat catatan Q2)
//        01 = HEARTBEAT : uo_out[1]=toggle berkala. Bukti clk &
//                         rst_n & logika dasar hidup, TANPA
//                         menyentuh SPI/ANN sama sekali.
//        10 = LOOPBACK  : uo_out[7:1]=ui_in[7:1] (echo langsung).
//                         Bukti wiring pin fisik benar, independen
//                         dari logika internal chip.
//        11 = SELFTEST  : uo_out[1]=self_test_done,
//                         uo_out[2]=self_test_pass. Uji vektor nol
//                         lewat datapath ann yang sesungguhnya --
//                         lihat catatan cakupan di ann_axis_wrapper.v
//
// [Q2] uo_out[7:1] pada mode NORMAL sekarang SELALU menampilkan 7
//      bit MSB dari hasil ANN terakhir, di-drive terus-menerus
//      tanpa protokol apa pun -- beda dari jalur SPI MISO yang
//      serial & transient (habis digeser keluar, hilang). Register
//      ini TIDAK menggantikan pembacaan SPI untuk pemakaian normal
//      (resolusinya cuma 7 bit MSB dari 16 bit), murni alat bantu
//      bring-up cepat pakai scope/logic analyzer tanpa decode SPI.
//
// [Q4] uio_out[5] = weights_loaded, SELALU tampil apa pun mode-nya
//      (status apakah weight/bias pernah berhasil dimuat sejak
//      reset -- lihat ann_axis_wrapper.v).
//
// Pin fisik yang TIDAK berubah dari revisi sebelumnya:
//   ui_in[0]=spi_cs_n, ui_in[1]=spi_sclk, ui_in[2]=spi_mosi
//   uio_out[0:4] = debug AXI-Stream (tvalid/tready/tlast x2),
//                  hanya berarti saat mode==NORMAL
//   uio_oe = 8'hFF (semua uio tetap output, TIDAK diubah revisi ini)
//
// Pin fisik yang masih menganggur setelah revisi ini (cadangan utk
// revisi berikutnya, mis. jalur load weight terpisah / UART bila
// jadi dipakai): ui_in[7:5] (kecuali sbg sumber echo LOOPBACK),
// uio_out[7:6].
// =============================================================
module tt_um_undip_ann_q610 #(
    // Lebar bit counter heartbeat yang dipakai sbg sumber toggle
    // (mode HEARTBEAT). Default 23 -> toggle lambat, enak diamati
    // manusia/scope di chip fisik. Testbench men-override ini jadi
    // nilai kecil supaya toggle teramati dalam waktu simulasi yang
    // wajar TANPA mengubah default untuk sintesis/chip sungguhan.
    parameter HB_DIV = 23
)(
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
    // -----------------------------------------------------------
    // 1. Alokasi Pin Fisik SPI (TIDAK BERUBAH)
    // -----------------------------------------------------------
    wire spi_cs_n = ui_in[0];
    wire spi_sclk = ui_in[1];
    wire spi_mosi = ui_in[2];

    // -----------------------------------------------------------
    // 1b. Sinkronisasi mode select (BARU, Q1) -- 2-FF, konsisten
    //     dgn gaya sinkronisasi sinyal SPI lain di deserializer.
    // -----------------------------------------------------------
    reg [1:0] mode_sync0, mode_sync1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mode_sync0 <= 2'b00;
            mode_sync1 <= 2'b00;
        end else begin
            mode_sync0 <= ui_in[4:3];
            mode_sync1 <= mode_sync0;
        end
    end
    wire [1:0] mode = mode_sync1;

    localparam MODE_NORMAL    = 2'b00;
    localparam MODE_HEARTBEAT = 2'b01;
    localparam MODE_LOOPBACK  = 2'b10;
    localparam MODE_SELFTEST  = 2'b11;

    wire self_test_en = (mode == MODE_SELFTEST);

    // -----------------------------------------------------------
    // 2. Heartbeat (BARU, Q1) -- counter bebas jalan terus (tidak
    //    direset tiap ganti mode, supaya fase konsisten). HB_DIV
    //    (parameter modul, default 23) menentukan laju toggle --
    //    sesuaikan dgn frekuensi clk target supaya enak diamati di
    //    logic analyzer / LED demo board.
    // -----------------------------------------------------------
    reg [HB_DIV:0] hb_counter;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) hb_counter <= 0;
        else        hb_counter <= hb_counter + 1'b1;
    end
    wire heartbeat_toggle = hb_counter[HB_DIV];

    // -----------------------------------------------------------
    // 3. Internal Wires (TIDAK BERUBAH)
    // -----------------------------------------------------------
    wire [15:0] axis_tdata;
    wire        axis_tvalid;
    wire        axis_tready;
    wire        axis_tlast;
    wire [15:0] m_axis_tdata;
    wire        m_axis_tvalid;
    wire        m_axis_tready;
    wire        m_axis_tlast;

    wire deserializer_ready;
    wire serializer_miso;

    wire self_test_done, self_test_pass, weights_loaded;

    // -----------------------------------------------------------
    // 4. Instansiasi Deserializer (TIDAK BERUBAH)
    // -----------------------------------------------------------
    spi_to_axis_deserializer #(.DATA_WIDTH(16)) u_deserializer (
        .clk(clk), .rst_n(rst_n),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi),
        .spi_miso(deserializer_ready),
        .m_axis_tdata(axis_tdata), .m_axis_tvalid(axis_tvalid),
        .m_axis_tready(axis_tready), .m_axis_tlast(axis_tlast)
    );

    // -----------------------------------------------------------
    // 5. Instansiasi Core ANN Wrapper (port BARU: self_test_en,
    //    self_test_done, self_test_pass, weights_loaded)
    // -----------------------------------------------------------
    ann_axis_wrapper #(
        .WIDTH(16), .FRAC_BIT(10),
        .WEIGHT_WIDTH(8), .WEIGHT_FRAC(4)
    ) u_ann_core (
        .aclk(clk), .aresetn(rst_n),
        .s_axis_tdata(axis_tdata), .s_axis_tvalid(axis_tvalid),
        .s_axis_tready(axis_tready), .s_axis_tlast(axis_tlast),
        .m_axis_tdata(m_axis_tdata), .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready), .m_axis_tlast(m_axis_tlast),
        .self_test_en(self_test_en),
        .self_test_done(self_test_done),
        .self_test_pass(self_test_pass),
        .weights_loaded(weights_loaded)
    );

    // -----------------------------------------------------------
    // 6. Instansiasi Serializer (TIDAK BERUBAH)
    // -----------------------------------------------------------
    axis_to_spi_serializer #(.DATA_WIDTH(16)) u_serializer (
        .clk(clk), .rst_n(rst_n),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk),
        .spi_miso(serializer_miso),
        .s_axis_tdata(m_axis_tdata), .s_axis_tvalid(m_axis_tvalid),
        .s_axis_tready(m_axis_tready), .s_axis_tlast(m_axis_tlast)
    );

    // -----------------------------------------------------------
    // 7. Mirror hasil ANN terakhir (BARU, Q2) -- register terpisah
    //    dari jalur AXI-Stream/SPI, tetap "held" walau m_axis_tdata
    //    sudah dikonsumsi serializer dan shift_reg-nya sudah habis
    //    digeser jadi nol.
    // -----------------------------------------------------------
    reg [15:0] last_ann_result;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) last_ann_result <= 16'h0000;
        else if (m_axis_tvalid && m_axis_tready) last_ann_result <= m_axis_tdata;
    end

    // -----------------------------------------------------------
    // 8. MUX uo_out[7:1] berdasarkan mode (BARU, Q1+Q2)
    // -----------------------------------------------------------
    reg [6:0] uo_high;
    always @(*) begin
        case (mode)
            MODE_NORMAL:    uo_high = last_ann_result[15:9];
            MODE_HEARTBEAT: uo_high = {6'b0, heartbeat_toggle};
            MODE_LOOPBACK:  uo_high = ui_in[7:1];
            MODE_SELFTEST:  uo_high = {5'b0, self_test_pass, self_test_done};
            default:        uo_high = 7'b0;
        endcase
    end

    // -----------------------------------------------------------
    // 9. MUX MISO fisik -- hanya berarti pada mode NORMAL. Pada
    //    mode lain sengaja dipaksa 0 supaya tidak ada makna ganda
    //    di pin yang sama.
    // -----------------------------------------------------------
    wire miso_bit = spi_cs_n ? deserializer_ready : serializer_miso;
    wire uo_bit0  = (mode == MODE_NORMAL) ? miso_bit : 1'b0;

    assign uo_out[0]   = ena ? uo_bit0 : 1'b0;
    assign uo_out[7:1] = ena ? uo_high : 7'b0;

    // -----------------------------------------------------------
    // 10. uio_out -- debug AXI-Stream (TIDAK BERUBAH, hanya berarti
    //     mode==NORMAL) + weights_loaded (BARU, Q4, selalu tampil)
    // -----------------------------------------------------------
    wire [4:0] axis_debug = {m_axis_tready, m_axis_tvalid, axis_tlast, axis_tready, axis_tvalid};
    assign uio_out[4:0] = ena ? ((mode == MODE_NORMAL) ? axis_debug : 5'b0) : 5'b0;
    assign uio_out[5]   = ena ? weights_loaded : 1'b0;
    assign uio_out[7:6] = 2'b0;

    assign uio_oe = 8'hFF;

endmodule