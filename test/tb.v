`default_nettype none
`timescale 1ns / 1ps

/*
 * tb.v -- wrapper standar Tiny Tapeout untuk cocotb.
 *
 * Cuma menginstansiasi top module dan menyediakan reg/wire dengan NAMA
 * SAMA PERSIS seperti port top module (ui_in, uo_out, uio_in, uio_out,
 * uio_oe, ena, clk, rst_n), supaya test.py bisa langsung memakai
 * dut.ui_in / dut.uo_out / dst tanpa prefix tambahan -- cocotb
 * menempel di modul `tb` ini (TOPLEVEL=tb di Makefile), dan sinyal2
 * ini terhubung langsung ke instance top module di bawah.
 *
 * Blok `ifdef GL_TEST menambahkan koneksi VPWR/VGND HANYA saat
 * simulasi gate-level (make GATES=yes, dipicu compile flag -DGL_TEST
 * di Makefile) -- karena hanya netlist hasil sintesis yang punya pin
 * power itu; RTL asli (af.v/ann.v/dst) tidak punya port VPWR/VGND
 * sama sekali. Tanpa power pin ini di-drive, semua sel standar sky130
 * di netlist gate-level akan diam di X selamanya -- itu penyebab
 * error "Can't convert LogicArray to int: it contains non-0/1 values"
 * yang muncul sebelumnya.
 */
module tb ();

    // Dump sinyal ke VCD supaya bisa dibuka gtkwave/surfer kalau perlu debug
    initial begin
        $dumpfile("tb.vcd");
        $dumpvars(0, tb);
        #1;
    end

    reg clk;
    reg rst_n;
    reg ena;
    reg [7:0] ui_in;
    reg [7:0] uio_in;
    wire [7:0] uo_out;
    wire [7:0] uio_out;
    wire [7:0] uio_oe;

`ifdef GL_TEST
    wire VPWR = 1'b1;
    wire VGND = 1'b0;
`endif

    // Ganti nama module di bawah kalau top_module berubah lagi
    tt_um_undip_ann_q610 user_project (
`ifdef GL_TEST
        .VPWR(VPWR),
        .VGND(VGND),
`endif
        .ui_in  (ui_in),
        .uo_out (uo_out),
        .uio_in (uio_in),
        .uio_out(uio_out),
        .uio_oe (uio_oe),
        .ena    (ena),
        .clk    (clk),
        .rst_n  (rst_n)
    );

endmodule
