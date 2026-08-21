# SPDX-License-Identifier: Apache-2.0
# test.py -- cocotb testbench untuk tt_um_undip_ann_q610
#
# Mengikuti rencana uji yang SAMA dengan tb_tt_um_undip_ann_q610.sv
# (testbench Vivado): reset, mode LOOPBACK, mode SELFTEST, transaksi
# SPI penuh (load_weights=1), lalu dua transaksi reuse-weight
# (load_weights=0) dengan vektor uji yang sudah divalidasi lewat
# simulasi Icarus & Vivado xsim sebelumnya.
#
# CATATAN mode HEARTBEAT: di gate-level sim, HB_DIV=23 (default,
# dipatri saat sintesis -- parameter tidak bisa di-override dari
# testbench terhadap netlist gate-level) berarti 1 periode toggle
# penuh = 2**23 siklus clock -- terlalu lama utk dijalankan tiap CI
# run. Testbench ini HANYA memeriksa mode HEARTBEAT tidak nge-hang
# dan bit-bit selain uo_out[1] diam (0), TIDAK menunggu toggle
# sungguhan terjadi. Perilaku toggle-nya sendiri sudah divalidasi di
# tb_tt_um_undip_ann_q610.sv (HB_DIV di-override kecil khusus di
# sana untuk mempercepat simulasi RTL).

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

CLOCK_PERIOD_NS = 20     # 50 MHz, bebas dipilih utk simulasi
SCLK_HALF_NS    = 100    # margin >> periode clk sistem utk sinkronisasi 2-FF

MODE_NORMAL    = 0b00
MODE_HEARTBEAT = 0b01
MODE_LOOPBACK  = 0b10
MODE_SELFTEST  = 0b11


class Bench:
    """Bit-bang SPI + mode-select lewat pin fisik ui_in, persis seperti
    host sungguhan akan lakukan. Tidak ada akses ke sinyal internal DUT."""

    def __init__(self, dut):
        self.dut = dut
        self.ui_in = 0x00

    def _write(self):
        self.dut.ui_in.value = self.ui_in

    def set_cs(self, level):
        self.ui_in = (self.ui_in & ~0x01) | (level & 1)
        self._write()

    def set_sclk(self, level):
        self.ui_in = (self.ui_in & ~0x02) | ((level & 1) << 1)
        self._write()

    def set_mosi(self, level):
        self.ui_in = (self.ui_in & ~0x04) | ((level & 1) << 2)
        self._write()

    def set_mode(self, mode):
        self.ui_in = (self.ui_in & ~0x18) | ((mode & 0x3) << 3)
        self._write()

    def set_loopback_bits(self, bits3):
        self.ui_in = (self.ui_in & ~0xE0) | ((bits3 & 0x7) << 5)
        self._write()

    async def spi_send_frame(self, frame24):
        for i in range(23, -1, -1):
            bit = (frame24 >> i) & 1
            self.set_mosi(bit)
            await Timer(SCLK_HALF_NS, units="ns")
            self.set_sclk(1)
            await Timer(SCLK_HALF_NS, units="ns")
            self.set_sclk(0)

    async def spi_send_word(self, data16, tlast):
        frame = ((tlast & 1) << 23) | (data16 & 0xFFFF)
        await self.spi_send_frame(frame)

    async def spi_write_txn(self, num_inputs, load_weights, payload_words):
        header = ((load_weights & 1) << 3) | (num_inputs & 0x7)
        self.set_cs(0)
        await Timer(SCLK_HALF_NS, units="ns")
        await self.spi_send_word(header, 0)
        n = len(payload_words)
        for idx, w in enumerate(payload_words):
            await self.spi_send_word(w, 1 if idx == n - 1 else 0)
        await Timer(SCLK_HALF_NS, units="ns")
        self.set_cs(1)
        await Timer(SCLK_HALF_NS * 2, units="ns")

    async def spi_read_word(self):
        data = 0
        await Timer(SCLK_HALF_NS, units="ns")
        for _ in range(16):
            miso = int(self.dut.uo_out.value) & 0x1
            data = ((data << 1) | miso) & 0xFFFF
            self.set_sclk(1)
            await Timer(SCLK_HALF_NS, units="ns")
            self.set_sclk(0)
            await Timer(SCLK_HALF_NS, units="ns")
        return data

    async def wait_ready(self, timeout_ns=20000):
        self.set_cs(1)
        elapsed = 0
        while (int(self.dut.uo_out.value) & 0x1) != 1:
            await Timer(20, units="ns")
            elapsed += 20
            if elapsed > timeout_ns:
                raise TimeoutError("wait_ready: timeout menunggu wrapper siap")

    async def spi_read_result(self):
        await self.wait_ready()
        self.set_cs(0)
        await Timer(SCLK_HALF_NS, units="ns")
        result = await self.spi_read_word()
        self.set_cs(1)
        await Timer(SCLK_HALF_NS * 2, units="ns")
        return result


@cocotb.test()
async def test_undip_ann_q610(dut):
    clock = Clock(dut.clk, CLOCK_PERIOD_NS, units="ns")
    cocotb.start_soon(clock.start())

    b = Bench(dut)

    # ---------------------------------------------------------------
    # Reset
    # ---------------------------------------------------------------
    dut.ena.value = 1
    dut.uio_in.value = 0
    dut.ui_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)
    b.set_mode(MODE_NORMAL)
    await ClockCycles(dut.clk, 5)

    assert (int(dut.uio_out.value) >> 5) & 1 == 0, \
        "Reset: weights_loaded harus 0"
    assert (int(dut.uo_out.value) >> 1) & 0x7F == 0, \
        "Reset: uo_out[7:1] harus diam"

    # ---------------------------------------------------------------
    # Mode LOOPBACK
    # ---------------------------------------------------------------
    b.set_mode(MODE_LOOPBACK)
    b.set_loopback_bits(0b101)
    await ClockCycles(dut.clk, 10)
    uo = int(dut.uo_out.value)
    ui = int(dut.ui_in.value)
    assert ((uo >> 1) & 0x7F) == ((ui >> 1) & 0x7F), \
        f"Loopback A: uo_out[7:1]={uo>>1:#04x} != ui_in[7:1]={ui>>1:#04x}"

    b.set_loopback_bits(0b010)
    await ClockCycles(dut.clk, 10)
    uo = int(dut.uo_out.value)
    ui = int(dut.ui_in.value)
    assert ((uo >> 1) & 0x7F) == ((ui >> 1) & 0x7F), \
        f"Loopback B: uo_out[7:1]={uo>>1:#04x} != ui_in[7:1]={ui>>1:#04x}"
    b.set_loopback_bits(0b000)

    # ---------------------------------------------------------------
    # Mode HEARTBEAT (cek ringan -- lihat catatan cakupan di atas)
    # ---------------------------------------------------------------
    b.set_mode(MODE_HEARTBEAT)
    await ClockCycles(dut.clk, 10)
    uo = int(dut.uo_out.value)
    assert (uo >> 2) & 0x3F == 0, "Heartbeat: bit selain uo_out[1] harus diam"
    b.set_mode(MODE_NORMAL)
    await ClockCycles(dut.clk, 5)

    # ---------------------------------------------------------------
    # Mode SELFTEST -- vektor nol lewat datapath ann sungguhan
    # ---------------------------------------------------------------
    b.set_mode(MODE_SELFTEST)
    await ClockCycles(dut.clk, 10)
    done = False
    for _ in range(3000):
        await ClockCycles(dut.clk, 1)
        if (int(dut.uo_out.value) >> 1) & 1:
            done = True
            break
    assert done, "Selftest: timeout menunggu self_test_done"
    assert (int(dut.uo_out.value) >> 2) & 1 == 1, \
        "Selftest: self_test_pass harus 1 (vektor nol -> af(0)=0x0200)"

    b.set_mode(MODE_NORMAL)
    await ClockCycles(dut.clk, 10)

    # ---------------------------------------------------------------
    # Transaksi penuh load_weights=1 (vektor sama dgn tb_tt_um_..sv):
    #   in0=0x0400, w_h0=0x10, pe1000=0x10, sisanya 0
    #   Ekspektasi: 0x029E
    # ---------------------------------------------------------------
    payload = [0] * 20
    payload[0] = 0x0400
    payload[4] = 0x1000
    payload[16] = 0x0010
    await b.spi_write_txn(4, 1, payload)
    result = await b.spi_read_result()
    assert (int(dut.uio_out.value) >> 5) & 1 == 1, \
        "Full-load: weights_loaded harus naik jadi 1"
    assert result == 0x029E, f"Full-load: dapat {result:#06x}, ekspektasi 0x029E"

    # ---------------------------------------------------------------
    # Reuse-weight, input sama -> harus sama persis (0x029E)
    # ---------------------------------------------------------------
    payload2 = [0] * 4
    payload2[0] = 0x0400
    await b.spi_write_txn(4, 0, payload2)
    result = await b.spi_read_result()
    assert result == 0x029E, \
        f"Reuse-weight (input sama): dapat {result:#06x}, ekspektasi 0x029E"

    # ---------------------------------------------------------------
    # Reuse-weight, input beda (in0=0) -> harus 0x0277 (bukti weight
    # lama benar-benar dipakai ulang, bukan output basi)
    # ---------------------------------------------------------------
    payload3 = [0] * 4
    await b.spi_write_txn(4, 0, payload3)
    result = await b.spi_read_result()
    assert result == 0x0277, \
        f"Reuse-weight (input beda): dapat {result:#06x}, ekspektasi 0x0277"

    dut._log.info("SEMUA CEK cocotb LULUS")
