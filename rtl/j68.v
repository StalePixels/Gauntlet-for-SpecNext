// Gauntlet for SpecNext
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The J68, a small 68000 with microcode, from third_party/j68. Its files choose
// memories that an FPGA of another maker has, except when verilator3 is defined.
// Then they are plain Verilog. ISE makes no block RAM of the microcode memory
// of that kind, so that one is here.

`define verilator3
`include "../third_party/j68/j68_addsub_32.v"
`include "../third_party/j68/j68_alu.v"
`include "../third_party/j68/j68_decode_rom.v"
`include "../third_party/j68/j68_decode.v"
`include "../third_party/j68/j68_flags.v"
`include "../third_party/j68/j68_loop.v"
`include "../third_party/j68/j68_test.v"
`include "../third_party/j68/j68_mem_io.v"
`include "../third_party/j68/cpu_j68.v"
`undef verilator3

// Port A reads the microcode, and port B reads and writes the registers of the
// 68000, in the last 64 words of the same memory. It is in three parts, each
// with a file from tools/j68_memory.py, so that ISE makes two block RAMs of the
// first two, with 9 bits: a byte that port B can write, and a bit that only the
// microcode has. Port B clears that bit where it writes, and nothing runs there.
module j68_dpram_2048x20
(
    input             reset,
    input             clock,
    input             clocken,
    input             rden_a,
    input      [10:0] address_a,
    output     [19:0] q_a,
    input       [1:0] wren_b,
    input      [10:0] address_b,
    input      [15:0] data_b,
    output     [15:0] q_b
);
    parameter RAM_INIT_FILE = "";      // set by cpu_j68, not used

    wire [8:0] low_a, high_a;
    reg  [1:0] top_a;
    reg        stop;                   // the reset gives the microcode's NOP

    j68_dpram_2048x9 #(.FILE("j68_low.mem")) low
        (clock, rden_a & clocken, address_a, low_a, clocken, wren_b[0], address_b, data_b[7:0], q_b[7:0]);
    j68_dpram_2048x9 #(.FILE("j68_high.mem")) high
        (clock, rden_a & clocken, address_a, high_a, clocken, wren_b[1], address_b, data_b[15:8], q_b[15:8]);

    (* rom_style = "distributed" *) reg [1:0] top [0:2047];
    initial $readmemb("j68_top.mem", top);

    always @(posedge clock) begin
        if (rden_a & clocken) top_a <= top[address_a];
        if (reset)
            stop <= 1'b1;
        else if (rden_a & clocken)
            stop <= 1'b0;
    end

    assign q_a = stop ? 20'hC0458 : {top_a, high_a[8], low_a[8], high_a[7:0], low_a[7:0]};
endmodule

module j68_dpram_2048x9
(
    input             clock,
    input             ena,
    input      [10:0] addra,
    output reg  [8:0] qa,
    input             enb,
    input             web,
    input      [10:0] addrb,
    input       [7:0] db,
    output reg  [7:0] qb
);
    parameter FILE = "";

    (* ram_style = "block" *) reg [8:0] mem [0:2047];
    initial $readmemb(FILE, mem);

    always @(posedge clock)
        if (ena) qa <= mem[addra];

    always @(posedge clock)
        if (enb) begin
            if (web) mem[addrb] <= {1'b0, db};
            qb <= mem[addrb][7:0];
        end
endmodule
