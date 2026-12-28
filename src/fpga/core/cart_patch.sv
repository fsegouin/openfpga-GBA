// Replace halfwords in the SDRAM cartridge copy from a patch file on SD.
// The file loads verbatim into the upper 16 MB of ROM space. Its header and
// record table (format in the README) are also kept here for the copy.
`default_nettype none
module cart_patch (
    input  wire        clk,
    input  wire        load_reset,       // a new set of data slots is loading
    input  wire        file_wr,
    input  wire [22:0] file_index,       // halfwords
    input  wire [15:0] file_data,

    input  wire        run, allow,
    input  wire        rom_wr,
    input  wire [23:0] rom_index,        // halfwords
    input  wire [15:0] rom_data,
    input  wire [31:0] cart_id,
    input  wire [7:0]  cart_version,

    output wire        active,           // file matches, copy only 16 MB
    output wire        replace,
    output wire [15:0] replace_data,
    output wire        complete,         // no patch, or every record applied
    output wire        failed
);
    localparam [2:0] WAIT = 0, HEADER = 1, OFF = 2, SEEK = 3,
                     ARMED = 4, VERIFY = 5, DONE = 6, FAIL = 7;
    (* ramstyle = "M10K, no_rw_check" *) reg [15:0] words [0:255];
    reg [2:0]  state = WAIT;
    reg        received = 0;
    reg [7:0]  addr;
    reg [15:0] word, expected;
    reg        matched;
    reg [1:0]  settle;                   // word and matched lag addr
    reg [5:0]  remaining;
    wire       step = &settle;

    assign active = state >= SEEK;
    assign replace = state == ARMED;
    assign replace_data = word;
    assign complete = state == OFF || state == DONE;
    assign failed = state == FAIL;

    // One comparator serves the header, record offsets and original values.
    always @(*) begin
        if (state == HEADER)
            case (addr[2:0])
                0: expected = {"P", "G"};
                1: expected = {"T", "A"};
                2: expected = {cart_id[23:16], cart_id[31:24]};
                3: expected = {cart_id[7:0], cart_id[15:8]};
                4: expected = 16'd1;
                5: expected = {8'd0, cart_version};
                6: expected = word > 16'd60 ? ~word : word;
                default: expected = 16'd0;
            endcase
        else
            case (addr[1:0])
                0: expected = {rom_index[14:0], 1'b0};
                1: expected = {8'd0, rom_index[22:15]};
                default: expected = rom_data;
            endcase
    end

    always @(posedge clk) begin
        if (file_wr && file_index[22:8] == 0)
            words[file_index[7:0]] <= file_data;
        word <= words[addr];
        matched <= word == expected;

        // A full 32 MB copy overwrites the file.
        if (load_reset || (rom_wr && rom_index[23]))
            received <= 0;
        else if (file_wr && file_index == 23'hff)
            received <= 1;

        settle <= settle + 1'b1;
        if (!run) begin
            state <= WAIT;
        end else begin
            case (state)
                WAIT: if (rom_wr && &rom_index[6:5]) begin
                    addr <= 0;
                    settle <= 0;
                    state <= allow && received ? HEADER : OFF;
                end
                HEADER: if (step) begin
                    addr <= addr + 1'b1;
                    if (addr[2:0] == 6)
                        remaining <= word[5:0];
                    if (!matched)
                        state <= OFF;
                    else if (addr[2:0] == 7)
                        state <= SEEK;
                end
                // At least 40 cycles separate copied halfwords.
                SEEK: begin
                    if (remaining == 0) begin
                        state <= DONE;
                    end else if (rom_wr) begin
                        addr[1:0] <= 0;
                        settle <= 0;
                    end else if (step && matched) begin
                        addr[1:0] <= addr[0] ? 2'd3 : 2'd1;
                        if (addr[0])
                            state <= ARMED;
                    end
                end
                ARMED: if (rom_wr) begin
                    addr[1:0] <= 2;
                    settle <= 0;
                    state <= VERIFY;
                end
                VERIFY: if (step) begin
                    addr <= addr + 8'd2;
                    remaining <= remaining - 1'b1;
                    state <= matched ? SEEK : FAIL;
                end
                default: ;
            endcase
        end
    end
endmodule
`default_nettype wire
