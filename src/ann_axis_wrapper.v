`timescale 1ns / 1ps

// =============================================================
// ann_axis_wrapper.v -- REVISI 2 (2026-08-21)
//
// Perubahan terhadap revisi sebelumnya. Lingkup revisi ini HANYA
// wrapper SPI/AXI -- modul ann.v / pe.v / af.v TIDAK disentuh.
//
// [Q4] PEMISAHAN LOAD WEIGHT/BIAS DARI LOAD INPUT AKTIVASI
//   Header word sekarang punya 2 field (sebelumnya cuma 1):
//     bit [2:0] = num_inputs      (SAMA seperti revisi sebelumnya)
//     bit [3]   = load_weights    (BARU)
//         1 = transaksi ini membawa 20 payload word penuh
//             (4 aktivasi + 16 word berisi 31 nilai weight/bias),
//             SAMA seperti protokol lama. Dipakai saat memang mau
//             mengubah weight/bias tersimpan.
//         0 = transaksi ini HANYA membawa 4 word aktivasi.
//             mem_wb (memori weight/bias) TIDAK ditulis ulang --
//             nilai yang tersimpan dari transaksi load_weights=1
//             TERAKHIR tetap dipakai. Ini mode operasi harian:
//             host tidak perlu kirim ulang 31 nilai weight/bias
//             tiap kali cuma mau inferensi baru.
//
//   CATATAN JUJUR soal revisi sebelumnya: ada jalur implisit yang
//   bisa mencapai efek mirip lewat early-tlast (tlast dinaikkan
//   sebelum 20 word selesai, membuat mem_wb yang sudah ada dipakai
//   apa adanya). Itu BUKAN fitur yang didesain sengaja -- tidak ada
//   penanda protokol eksplisit, dan tidak ada testbench yang
//   menguji jalur itu secara sadar. Revisi ini MENGGANTI jalur
//   implisit tsb dengan field header eksplisit (bit 3). tlast
//   sekarang murni menandai akhir transaksi yang valid, bukan lagi
//   mekanisme utama untuk "skip weight".
//
// [Q1] MODE UJI-MANDIRI (self_test_en, port BARU)
//   Saat self_test_en=1, wrapper:
//     - menahan FSM SPI normal di S_WR_HEADER (tidak menerima
//       tulisan baru -- mencegah dua sumber kontrol berebut akses
//       ke instance `ann` yang sama)
//     - mem-mux SEMUA input `ann` (4 aktivasi + 31 weight/bias) ke
//       konstanta nol
//     - menjalankan satu siklus compute penuh lewat FSM `ann` yang
//       SAMA (bukan salinan/model terpisah -- ini benar-benar
//       menjalankan silikon PE+AF yang sesungguhnya), menangkap
//       ann_done, membandingkan final_out ke 16'h0200 (= af(0),
//       sesuai tabel ROM af.v alamat 8'h00), lalu melaporkan
//       self_test_done / self_test_pass.
//
//   CATATAN CAKUPAN (jangan overclaim): vektor nol ini HANYA
//   membuktikan (a) urutan FSM `ann` (6 neuron, semua state
//   MAC/BIAS/BIAS_WT/AF_TRIGGER/AF_CAPTURE) benar-benar berjalan
//   sampai selesai, (b) pengalamatan ROM af.v pada alamat 0
//   benar, (c) sinyal done/handshake bekerja. Ia TIDAK menguji
//   jalur aritmatika non-zero (multiply/shift/saturasi) di pe.v.
//   Itu tetap perlu diverifikasi lewat simulasi RTL non-trivial
//   (lihat tb_undip_ann_tt.sv) dan/atau inferensi nyata via SPI
//   setelah chip jadi.
//
// [Q2] FLAG weights_loaded (port BARU, output)
//   Di-set 1 pada saat SATU transaksi load_weights=1 selesai
//   (state pindah ke S_COMPUTE), TIDAK PERNAH di-clear kecuali
//   reset. Dipetakan ke pin fisik di top module supaya bisa dicek
//   kapan saja tanpa decode protokol SPI apa pun -- menjawab
//   "bagaimana tahu weight sudah termuat sebelum jalan normal".
// =============================================================
module ann_axis_wrapper #(
    parameter WIDTH        = 16,
    parameter FRAC_BIT     = 10,
    parameter WEIGHT_WIDTH = 8,
    parameter WEIGHT_FRAC  = 4
)(
    input wire aclk,
    input wire aresetn,
    input  wire signed [WIDTH-1:0] s_axis_tdata,
    input  wire                    s_axis_tvalid,
    output wire                    s_axis_tready,
    input  wire                    s_axis_tlast,
    output wire signed [WIDTH-1:0] m_axis_tdata,
    output wire                    m_axis_tvalid,
    input  wire                    m_axis_tready,
    output wire                    m_axis_tlast,

    // ---- BARU (Q1 / Q2 / Q4) ----
    input  wire                    self_test_en,
    output wire                    self_test_done,
    output wire                    self_test_pass,
    output wire                    weights_loaded
);

    // =========================================================
    // FORMAT PAYLOAD (topologi 4-5-1, tidak berubah dari revisi
    // sebelumnya untuk kasus load_weights=1):
    //   word 0..3   : 4 aktivasi (in0..in3), 16-bit Q(FRAC_BIT)
    //   word 4..19  : 16 word berisi 31 nilai bobot+bias 8-bit
    //                 Q(WEIGHT_FRAC), 2 nilai/word (byte atas =
    //                 indeks genap, byte bawah = indeks ganjil).
    //                 Word terakhir (k=15) hanya byte atas valid
    //                 (indeks 30), byte bawah diabaikan.
    //   Urutan 31 nilai (harus sama dgn urutan port `ann`):
    //     idx  0..19 = w_h0..w_h19   (4 input x 5 neuron)
    //     idx 20..24 = bias0..bias4
    //     idx 25..29 = pe1000..pe1004
    //     idx 30     = bbias0
    //
    //   HEADER WORD (BARU):
    //     bit [2:0] = num_inputs
    //     bit [3]   = load_weights (1=kirim 20 word, 0=kirim 4 word)
    //     bit [15:4]= cadangan, diabaikan
    //
    //   Keluaran: 1 word (sigmoid mentah Q6.10), host yang threshold.
    // =========================================================
    localparam NUM_ACT_WORDS = 4;
    localparam NUM_WB_VALUES = 31;
    localparam NUM_WB_WORDS  = 16; // ceil(31/2)
    localparam NUM_PAYLOAD_WORDS = NUM_ACT_WORDS + NUM_WB_WORDS; // 20
    localparam LOAD_WEIGHTS_BIT  = 3;

    localparam [WIDTH-1:0] EXPECTED_SELFTEST_OUT = 16'h0200; // af(0)

    reg signed [WIDTH-1:0]        mem_act [0:NUM_ACT_WORDS-1];
    reg signed [WEIGHT_WIDTH-1:0] mem_wb  [0:NUM_WB_VALUES-1];

    reg [5:0] write_ptr;
    reg [2:0] num_in_reg;
    reg       load_weights_reg;
    reg       weights_loaded_r;

    reg ann_en_normal;
    wire signed [WIDTH-1:0] ann_result;
    wire ann_done;

    localparam S_WR_HEADER = 2'd0;
    localparam S_WR_PAYLOAD= 2'd1;
    localparam S_COMPUTE   = 2'd2;
    localparam S_SEND_OUT  = 2'd3;

    reg [1:0] state;
    reg m_valid;

    assign s_axis_tready = (!self_test_en) &&
                            ((state == S_WR_HEADER) || (state == S_WR_PAYLOAD));

    wire [5:0] wb_word_idx = write_ptr - NUM_ACT_WORDS[5:0]; // 0..15
    wire [5:0] wb_idx_hi   = {wb_word_idx[4:0], 1'b0};       // = wb_word_idx*2
    wire [5:0] wb_idx_lo   = wb_idx_hi + 6'd1;

    // Batas write_ptr transaksi ini tergantung load_weights_reg
    // yang ditangkap dari header (Q4).
    wire [5:0] payload_last_idx = load_weights_reg ?
                                   (NUM_PAYLOAD_WORDS[5:0] - 6'd1) :
                                   (NUM_ACT_WORDS[5:0]     - 6'd1);

    integer k;
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            state             <= S_WR_HEADER;
            write_ptr         <= 6'd0;
            num_in_reg        <= 3'd4;
            load_weights_reg  <= 1'b0;
            ann_en_normal     <= 1'b0;
            m_valid           <= 1'b0;
            weights_loaded_r  <= 1'b0;
            for (k = 0; k < NUM_ACT_WORDS; k = k + 1) mem_act[k] <= {WIDTH{1'b0}};
            for (k = 0; k < NUM_WB_VALUES; k = k + 1) mem_wb[k]  <= {WEIGHT_WIDTH{1'b0}};
        end else if (self_test_en) begin
            // Mode uji-mandiri aktif: tahan FSM SPI normal di
            // posisi aman, JANGAN sentuh mem_act/mem_wb/weights_loaded_r
            // supaya weight/bias tersimpan tetap utuh begitu kembali
            // ke mode normal.
            state         <= S_WR_HEADER;
            write_ptr     <= 6'd0;
            ann_en_normal <= 1'b0;
            m_valid       <= 1'b0;
        end else begin
            case (state)
                S_WR_HEADER: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        num_in_reg       <= s_axis_tdata[2:0];
                        load_weights_reg <= s_axis_tdata[LOAD_WEIGHTS_BIT];
                        write_ptr        <= 6'd0;
                        state            <= S_WR_PAYLOAD;
                    end
                end

                S_WR_PAYLOAD: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        if (write_ptr < NUM_ACT_WORDS[5:0]) begin
                            mem_act[write_ptr[1:0]] <= s_axis_tdata;
                        end else if (load_weights_reg) begin
                            // Guard load_weights_reg: kalau 0, cabang ini
                            // seharusnya tidak pernah tercapai karena FSM
                            // sudah pindah ke S_COMPUTE begitu write_ptr
                            // mencapai NUM_ACT_WORDS-1. Dipertahankan
                            // sebagai lapis proteksi kedua terhadap mem_wb.
                            mem_wb[wb_idx_hi] <= s_axis_tdata[WIDTH-1 -: WEIGHT_WIDTH];
                            if (wb_idx_lo < NUM_WB_VALUES[5:0])
                                mem_wb[wb_idx_lo] <= s_axis_tdata[WEIGHT_WIDTH-1:0];
                        end

                        if (write_ptr == payload_last_idx || s_axis_tlast) begin
                            state         <= S_COMPUTE;
                            ann_en_normal <= 1'b1;
                            if (load_weights_reg) weights_loaded_r <= 1'b1;
                        end else begin
                            write_ptr <= write_ptr + 6'd1;
                        end
                    end
                end

                S_COMPUTE: begin
                    if (ann_done) begin
                        ann_en_normal <= 1'b0;
                        state         <= S_SEND_OUT;
                        m_valid       <= 1'b1;
                    end
                end

                S_SEND_OUT: begin
                    if (m_axis_tvalid && m_axis_tready) begin
                        m_valid <= 1'b0;
                        state   <= S_WR_HEADER;
                    end
                end
            endcase
        end
    end

    assign m_axis_tvalid  = m_valid;
    assign m_axis_tdata   = ann_result;
    assign m_axis_tlast   = m_valid; // 1 word keluaran -> tlast langsung di word itu
    assign weights_loaded = weights_loaded_r;

    // =========================================================
    // MODE UJI-MANDIRI (Q1) -- kontrol terpisah, berbagi 1
    // instance `ann` yang sama lewat mux di bawah (bukan
    // duplikasi datapath).
    // =========================================================
    reg self_test_en_d;
    reg ann_en_selftest;
    reg selftest_done_reg, selftest_pass_reg;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            self_test_en_d    <= 1'b0;
            ann_en_selftest    <= 1'b0;
            selftest_done_reg  <= 1'b0;
            selftest_pass_reg  <= 1'b0;
        end else begin
            self_test_en_d <= self_test_en;
            if (self_test_en) begin
                ann_en_selftest <= 1'b1; // tetap 1 selama mode aktif
                if (!self_test_en_d) begin
                    // baru masuk mode uji-mandiri: bersihkan status lama
                    selftest_done_reg <= 1'b0;
                    selftest_pass_reg <= 1'b0;
                end else if (ann_done) begin
                    selftest_done_reg <= 1'b1;
                    selftest_pass_reg <= (ann_result == EXPECTED_SELFTEST_OUT);
                end
            end else begin
                ann_en_selftest   <= 1'b0;
                selftest_done_reg <= 1'b0;
                selftest_pass_reg <= 1'b0;
            end
        end
    end

    assign self_test_done = selftest_done_reg;
    assign self_test_pass = selftest_pass_reg;

    wire ann_en_to_core = self_test_en ? ann_en_selftest : ann_en_normal;

    // ---------------------------------------------------------
    // PERBAIKAN PENTING (ditemukan lewat simulasi, bukan cuma
    // tinjauan kode): `ann` adalah 1 instance yang DIPAKAI
    // BERGANTIAN oleh jalur normal & jalur self-test. Selama
    // self_test_en=1, ann_en_selftest ditahan 1 TERUS-MENERUS,
    // artinya FSM internal `ann` (state/mac_idx/neuron_idx) hampir
    // selalu sedang di TENGAH siklus compute, BUKAN diam di
    // ST_IDLE. Kalau mode berpindah (self_test_en berubah, ke arah
    // manapun) SAAT FSM internal itu lagi di tengah jalan, `en`
    // yang dilihat `ann` otomatis jatuh ke 0 sesaat (menunggu
    // sumber baru mulai), tapi state/mac_idx/neuron_idx-nya CUMA
    // membeku di posisi terakhir -- TIDAK reset. Begitu jalur baru
    // akhirnya meng-assert en lagi, `ann` melanjutkan dari posisi
    // beku itu, bukan mulai bersih dari neuron 0. Hasilnya:
    // komputasi pertama setelah keluar dari mode uji-mandiri bisa
    // memakai campuran hidden_af_reg basi (sisa vektor nol
    // self-test) dengan weight/input BARU -- salah, walau
    // input/weight sudah benar tersimpan di memori.
    //
    // Perbaikan: pulsa `clr` 1 siklus ke `ann` setiap kali
    // self_test_en BERGANTI (ke arah manapun), memaksa FSM internal
    // `ann` kembali ke ST_IDLE yang bersih sebelum jalur mana pun
    // (normal atau self-test) mulai memakainya.
    // ---------------------------------------------------------
    wire ann_clr_on_mode_switch = (self_test_en != self_test_en_d);

    // =========================================================
    // Instance ANN tunggal -- input di-mux nol saat self_test_en=1
    // (Q1), atau data tersimpan saat operasi normal (Q4).
    // =========================================================
    wire signed [WEIGHT_WIDTH-1:0] Z8 = {WEIGHT_WIDTH{1'b0}};

    ann #(.WIDTH(WIDTH), .FRAC_BIT(FRAC_BIT), .MAX_IN(4),
          .WEIGHT_WIDTH(WEIGHT_WIDTH), .WEIGHT_FRAC(WEIGHT_FRAC)) U_ANN (
        .clk(aclk), .rst_n(aresetn), .en(ann_en_to_core), .clr(ann_clr_on_mode_switch),
        .num_inputs(self_test_en ? 3'd4 : num_in_reg),

        .in0(self_test_en ? {WIDTH{1'b0}} : mem_act[0]),
        .in1(self_test_en ? {WIDTH{1'b0}} : mem_act[1]),
        .in2(self_test_en ? {WIDTH{1'b0}} : mem_act[2]),
        .in3(self_test_en ? {WIDTH{1'b0}} : mem_act[3]),

        .w_h0 (self_test_en ? Z8 : mem_wb[0]),  .w_h1 (self_test_en ? Z8 : mem_wb[1]),
        .w_h2 (self_test_en ? Z8 : mem_wb[2]),  .w_h3 (self_test_en ? Z8 : mem_wb[3]),
        .w_h4 (self_test_en ? Z8 : mem_wb[4]),  .w_h5 (self_test_en ? Z8 : mem_wb[5]),
        .w_h6 (self_test_en ? Z8 : mem_wb[6]),  .w_h7 (self_test_en ? Z8 : mem_wb[7]),
        .w_h8 (self_test_en ? Z8 : mem_wb[8]),  .w_h9 (self_test_en ? Z8 : mem_wb[9]),
        .w_h10(self_test_en ? Z8 : mem_wb[10]), .w_h11(self_test_en ? Z8 : mem_wb[11]),
        .w_h12(self_test_en ? Z8 : mem_wb[12]), .w_h13(self_test_en ? Z8 : mem_wb[13]),
        .w_h14(self_test_en ? Z8 : mem_wb[14]), .w_h15(self_test_en ? Z8 : mem_wb[15]),
        .w_h16(self_test_en ? Z8 : mem_wb[16]), .w_h17(self_test_en ? Z8 : mem_wb[17]),
        .w_h18(self_test_en ? Z8 : mem_wb[18]), .w_h19(self_test_en ? Z8 : mem_wb[19]),

        .bias0(self_test_en ? Z8 : mem_wb[20]), .bias1(self_test_en ? Z8 : mem_wb[21]),
        .bias2(self_test_en ? Z8 : mem_wb[22]), .bias3(self_test_en ? Z8 : mem_wb[23]),
        .bias4(self_test_en ? Z8 : mem_wb[24]),

        .pe1000(self_test_en ? Z8 : mem_wb[25]), .pe1001(self_test_en ? Z8 : mem_wb[26]),
        .pe1002(self_test_en ? Z8 : mem_wb[27]), .pe1003(self_test_en ? Z8 : mem_wb[28]),
        .pe1004(self_test_en ? Z8 : mem_wb[29]),

        .bbias0(self_test_en ? Z8 : mem_wb[30]),

        .final_out(ann_result),
        .done(ann_done)
    );
endmodule