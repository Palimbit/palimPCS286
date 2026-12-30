/*  This file is part of JTOPL.

    JTOPL is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    JTOPL is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with JTOPL.  If not, see <http://www.gnu.org/licenses/>.

    Tables: Jose Tejada Gomez, jtopl_logsin.v (13-6-2020) and
    jtopl_exprom.v (20-6-2020).
    Local patch (Palimbit, 2026): the two tables in one memory with two
    read ports. jtopl_compact_rom.hex is made by a script from those two
    files: words 0-255 are the logarithmic sine, words 256-511 the
    exponential. The memory is an altsyncram of Quartus; with
    JTOPL_ROM_MODEL defined it is an array read from jtopl_compact_rom.mem,
    the same words as text, in the directory of the simulation.
*/

module jtopl_compact_rom(
    input             clk,
    input             cen,
    input      [ 7:0] addr_a,
    output     [11:0] logsin,
    input      [ 7:0] addr_b,
    output     [ 9:0] exp
);

wire [11:0] q_b;
assign exp = q_b[9:0];

`ifdef JTOPL_ROM_MODEL
reg [11:0] lut[0:511];
reg [ 8:0] word_a, word_b;
initial $readmemh("jtopl_compact_rom.mem", lut);
always @(posedge clk) if(cen) begin
    word_a <= {1'b0,addr_a};
    word_b <= {1'b1,addr_b};
end
assign logsin = lut[word_a];
assign q_b    = lut[word_b];
`else
altsyncram #(
    .operation_mode                     ( "BIDIR_DUAL_PORT"       ),
    .width_a                            ( 12                      ),
    .widthad_a                          ( 9                       ),
    .numwords_a                         ( 512                     ),
    .width_b                            ( 12                      ),
    .widthad_b                          ( 9                       ),
    .numwords_b                         ( 512                     ),
    .outdata_reg_a                      ( "UNREGISTERED"          ),
    .outdata_reg_b                      ( "UNREGISTERED"          ),
    .address_reg_b                      ( "CLOCK0"                ),
    .indata_reg_b                       ( "CLOCK0"                ),
    .wrcontrol_wraddress_reg_b          ( "CLOCK0"                ),
    .clock_enable_input_a               ( "NORMAL"                ),
    .clock_enable_input_b               ( "NORMAL"                ),
    .clock_enable_output_a              ( "BYPASS"                ),
    .clock_enable_output_b              ( "BYPASS"                ),
    .read_during_write_mode_mixed_ports ( "DONT_CARE"             ),
    .init_file                          ( "jtopl_compact_rom.hex" ),
    .intended_device_family             ( "Cyclone IV E"          ),
    .lpm_type                           ( "altsyncram"            )
) u_rom (
    .clock0     ( clk             ),
    .clocken0   ( cen             ),
    .address_a  ( {1'b0,addr_a}   ),
    .address_b  ( {1'b1,addr_b}   ),
    .wren_a     ( 1'b0            ),
    .wren_b     ( 1'b0            ),
    .data_a     ( 12'd0           ),
    .data_b     ( 12'd0           ),
    .q_a        ( logsin          ),
    .q_b        ( q_b             )
);
`endif

endmodule
