`timescale 1ns / 1ps

module spi_to_axis_deserializer #(
    parameter DATA_WIDTH = 16
)(
    input  wire                  clk,       // System Clock Tiny Tapeout
    input  wire                  rst_n,     // Active-low Reset
    
    // Antarmuka Fisik SPI (Dari Pin Luar / Pad)
    input  wire                  spi_cs_n,  // Chip Select (Active Low)
    input  wire                  spi_sclk,  // SPI Serial Clock
    input  wire                  spi_mosi,  // Master Out Slave In
    output wire                  spi_miso,  // Master In Slave Out (Status Ready)

    // Antarmuka AXI4-Stream Master (Ke Wrapper ANN)
    output reg [DATA_WIDTH-1:0]  m_axis_tdata,
    output reg                   m_axis_tvalid,
    input  wire                  m_axis_tready,
    output reg                   m_axis_tlast
);

    // =========================================================
    // 1. SINKRONISASI DOMAIN CLOCK (2-Stage DFF Synchronizer)
    // =========================================================
    reg [1:0] cs_n_sync;
    reg [1:0] sclk_sync;
    reg [1:0] mosi_sync;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cs_n_sync <= 2'b11;
            sclk_sync <= 2'b00;
            mosi_sync <= 2'b00;
        end else begin
            cs_n_sync <= {cs_n_sync[0], spi_cs_n};
            sclk_sync <= {sclk_sync[0], spi_sclk};
            mosi_sync <= {mosi_sync[0], spi_mosi};
        end
    end

    wire cs_n_active = ~cs_n_sync[1];
    
    // Deteksi Edge SCLK di Domain Clock Sistem
    wire sclk_rising  = (sclk_sync[1] == 1'b0) && (sclk_sync[0] == 1'b1);

    // =========================================================
    // 2. FINITE STATE MACHINE (FSM) & SHIFT REGISTER
    //
    // ST_DONE (BARU): setelah word ber-tlast=1 (penanda akhir payload)
    // selesai ditransfer, FSM diam total dan MENGABAIKAN aktivitas SCLK
    // sampai CS_N benar-benar dilepas (naik) lalu ditarik rendah lagi.
    // Ini mencegah pulsa SCLK di fase baca-hasil (setelah payload selesai,
    // CS_N masih rendah) disalahartikan sebagai frame payload baru --
    // yang sebelumnya bisa memicu penulisan data acak ke wrapper kalau
    // wrapper kebetulan sudah kembali siap (S_WR_HEADER) di saat yang sama.
    // =========================================================
    localparam ST_IDLE    = 2'd0;
    localparam ST_SHIFT   = 2'd1;
    localparam ST_TRANSFER= 2'd2;
    localparam ST_DONE    = 2'd3;

    reg [1:0] state;
    reg [23:0] shift_reg;
    reg [4:0]  bit_cnt;

    assign spi_miso = m_axis_tready; // Indikasi status ke Master jika buffer AXI siap

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            shift_reg     <= 24'd0;
            bit_cnt       <= 5'd0;
            m_axis_tdata  <= {DATA_WIDTH{1'b0}};
            m_axis_tvalid <= 1'b0;
            m_axis_tlast  <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: begin
                    m_axis_tvalid <= 1'b0;
                    m_axis_tlast  <= 1'b0;
                    bit_cnt       <= 5'd0;
                    if (cs_n_active) begin
                        state <= ST_SHIFT;
                    end
                end

                ST_SHIFT: begin
                    if (!cs_n_active) begin
                        state <= ST_IDLE; // Transaksi dibatalkan jika CS_N naik
                    end else if (sclk_rising) begin
                        shift_reg <= {shift_reg[22:0], mosi_sync[1]};
                        
                        if (bit_cnt == 5'd23) begin
                            bit_cnt <= 5'd0;
                            state   <= ST_TRANSFER;
                        end else begin
                            bit_cnt <= bit_cnt + 5'd1;
                        end
                    end
                end

                ST_TRANSFER: begin
                    // Tembakkan payload ke bus AXI4-Stream
                    m_axis_tdata  <= shift_reg[15:0];
                    m_axis_tlast  <= shift_reg[23]; // Bit 23 sebagai flag TLAST
                    m_axis_tvalid <= 1'b1;

                    // Tunggu Handshake AXI (TVALID & TREADY)
                    if (m_axis_tvalid && m_axis_tready) begin
                        m_axis_tvalid <= 1'b0;
                        if (m_axis_tlast) begin
                            // Payload selesai -- berhenti total sampai CS_N dilepas
                            m_axis_tlast <= 1'b0;
                            state        <= ST_DONE;
                        end else begin
                            m_axis_tlast <= 1'b0;
                            if (cs_n_active)
                                state <= ST_SHIFT; // Siap menerima paket 24-bit berikutnya
                            else
                                state <= ST_IDLE;
                        end
                    end
                end

                ST_DONE: begin
                    // Diam total: abaikan SCLK/MOSI. Cuma CS_N naik yang
                    // mengeluarkan kita dari state ini, menutup sesi transaksi.
                    if (!cs_n_active) begin
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule