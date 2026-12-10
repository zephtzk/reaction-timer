/*
 * Checker animation adapted from the VGA example.
 * Copyright (c) 2024 Renaldas Zioma
 * based on the VGA examples by Uri Shaked
 * SPDX-License-Identifier: Apache-2.0
 */

`timescale 1us/1ns
`default_nettype none

// One-button VGA reaction timer. Use 25.175 MHz with the 640x480 sync generator.
module tt_um_zephtzk_reactiontimer #(
    parameter integer CLOCK_HZ = 25_175_000
) (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
    // CLOCK_HZ must be a positive multiple of 1 kHz.
    localparam integer CYCLES_PER_MS = CLOCK_HZ / 1000;
    localparam integer DIVIDER_WIDTH = CYCLES_PER_MS > 1 ? $clog2(CYCLES_PER_MS) : 1;
    localparam [DIVIDER_WIDTH-1:0] DIVIDER_LAST = CYCLES_PER_MS - 1;

    reg [DIVIDER_WIDTH-1:0] divider;
    reg [3:0] ms_in_step;
    wire tick_ms = divider == DIVIDER_LAST;
    wire tick_10ms = tick_ms && ms_in_step == 4'd9;
    wire begin_wait;
    wire show_cue;

    wire hsync;
    wire vsync;
    wire video_active;
    wire [9:0] pix_x;
    wire [9:0] pix_y;

    hvsync_generator video_timing (
        .clk(clk), .reset(!rst_n), .hsync(hsync), .vsync(vsync),
        .display_on(video_active), .hpos(pix_x), .vpos(pix_y)
    );

    // The next clock starts pixel (0, 0) with the supplied 800x525 raster.
    wire frame_end = pix_x == 10'd799 && pix_y == 10'd524;

    always @(posedge clk) begin
        if (!rst_n) begin
            divider <= 0;
            ms_in_step <= 0;
        end else if (show_cue) begin
            divider <= 0;
            ms_in_step <= 0;
        end else if (tick_ms) begin
            divider <= 0;
            if (tick_10ms || begin_wait)
                ms_in_step <= 0;
            else
                ms_in_step <= ms_in_step + 1'b1;
        end else begin
            divider <= divider + 1'b1;
        end
    end

    // Synchronize the button, then require five consecutive 1 ms samples.
    // Assume the button is pressed at reset until a release is observed.
    reg button_meta;
    reg button_sync;
    reg button_down;
    reg [2:0] debounce_count;
    wire button_changed = tick_ms && button_sync != button_down && debounce_count == 3'd4;
    wire button_pressed = button_changed && button_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            button_meta <= 1'b1;
            button_sync <= 1'b1;
            button_down <= 1'b1;
            debounce_count <= 0;
        end else begin
            button_meta <= ui_in[0];
            button_sync <= button_meta;
            if (tick_ms) begin
                if (button_changed) begin
                    button_down <= button_sync;
                    debounce_count <= 0;
                end else if (button_sync == button_down) begin
                    debounce_count <= 0;
                end else begin
                    debounce_count <= debounce_count + 1'b1;
                end
            end
        end
    end

    // Advance the LFSR once per millisecond and sample it on the arm release.
    reg [7:0] lfsr;
    always @(posedge clk) begin
        if (!rst_n)
            lfsr <= 8'h01;
        else if (tick_ms)
            lfsr <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};
    end

    localparam [2:0] IDLE         = 3'd0;
    localparam [2:0] WAIT_RELEASE = 3'd1;
    localparam [2:0] WAIT_CUE     = 3'd2;
    localparam [2:0] MEASURING    = 3'd3;
    localparam [2:0] RESULT       = 3'd4;
    localparam [2:0] FALSE_START  = 3'd5;
    localparam [2:0] TIMEOUT      = 3'd6;
    localparam [2:0] SHOW_RESULT  = 3'd7;

    reg [2:0] state;
    assign begin_wait = state == WAIT_RELEASE && button_changed && !button_sync;
    // Binary during the wait, packed decimal hundredths during measurement.
    reg [9:0] timer;
    wire wait_done = timer[6:0] == 0;
    assign show_cue = state == WAIT_CUE && wait_done && !button_sync && frame_end;

    wire cue_visible = state == MEASURING || state == SHOW_RESULT;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            timer <= 0;
        end else begin
            case (state)
                IDLE, RESULT, FALSE_START, TIMEOUT: begin
                    if (button_pressed)
                        state <= WAIT_RELEASE;
                end
                WAIT_RELEASE: begin
                    // Restart the 10 ms phase on the debounced release.
                    if (begin_wait) begin
                        timer <= {3'b000, 1'b1, lfsr[5:0]}; // 64 to 127 ticks
                        state <= WAIT_CUE;
                    end
                end
                WAIT_CUE: begin
                    if (button_pressed) begin
                        state <= FALSE_START;
                    end else if (show_cue) begin
                        state <= MEASURING;
                    end else if (tick_10ms && !wait_done) begin
                        timer[6:0] <= timer[6:0] - 1'b1;
                    end
                end
                MEASURING: begin
                    if (tick_10ms) begin
                        // Count in decimal so the renderer can use the digits directly.
                        if (timer[3:0] == 4'd9) begin
                            timer[3:0] <= 0;
                            if (timer[7:4] == 4'd9) begin
                                timer[7:4] <= 0;
                                timer[9:8] <= timer[9:8] + 1'b1;
                            end else begin
                                timer[7:4] <= timer[7:4] + 1'b1;
                            end
                        end else begin
                            timer[3:0] <= timer[3:0] + 1'b1;
                        end
                    end

                    if (button_pressed)
                        state <= SHOW_RESULT;
                    else if (tick_10ms && timer == {2'd2, 4'd5, 4'd4})
                        state <= TIMEOUT;
                end
                SHOW_RESULT: begin
                    // The time is already frozen. Reveal it at the next frame boundary.
                    if (frame_end)
                        state <= RESULT;
                end
                default: begin
                    state <= IDLE;
                    timer <= 0;
                end
            endcase
        end
    end

    // Four seven-segment digits show milliseconds. The last digit is always zero.
    // Render in 8x8 pixel cells to keep the coordinate decoding small.
    wire [2:0] digit_slot = pix_x[8:6];
    wire digit_area = !pix_x[9] && digit_slot >= 3'd3 && digit_slot <= 3'd6 &&
                      (pix_y[9:6] == 4'd3 || pix_y[9:6] == 4'd4);
    wire [2:0] glyph_x = pix_x[5:3];
    wire [3:0] glyph_y = pix_y[6:3] ^ 4'b1000; // y relative to 192, in cells

    reg [3:0] digit;
    always @* begin
        case (digit_slot)
            3'd3: digit = {2'b00, timer[9:8]};
            3'd4: digit = timer[7:4];
            3'd5: digit = timer[3:0];
            default: digit = 4'd0;
        endcase
    end

    reg [6:0] segments; // a, b, c, d, e, f, g
    always @* begin
        case (digit)
            4'd0: segments = 7'h7e;
            4'd1: segments = 7'h30;
            4'd2: segments = 7'h6d;
            4'd3: segments = 7'h79;
            4'd4: segments = 7'h33;
            4'd5: segments = 7'h5b;
            4'd6: segments = 7'h5f;
            4'd7: segments = 7'h70;
            4'd8: segments = 7'h7f;
            4'd9: segments = 7'h7b;
            default: segments = 7'h00;
        endcase
    end

    wire horizontal = glyph_x >= 3'd2 && glyph_x <= 3'd5;
    wire upper = glyph_y >= 4'd1 && glyph_y <= 4'd4;
    wire lower = glyph_y >= 4'd6 && glyph_y <= 4'd9;
    wire ink = digit_area && (
        (horizontal && ((glyph_y == 4'd0 && segments[6]) ||
                        (glyph_y == 4'd5 && segments[0]) ||
                        (glyph_y == 4'd10 && segments[3]))) ||
        (glyph_x == 3'd1 && ((upper && segments[1]) || (lower && segments[2]))) ||
        (glyph_x == 3'd6 && ((upper && segments[5]) || (lower && segments[4])))
    );

    // Advance the checker animation on the pixel clock at each frame boundary.
    reg [9:0] animation_frame;
    always @(posedge clk) begin
        if (!rst_n)
            animation_frame <= 0;
        else if (frame_end)
            animation_frame <= animation_frame + 1'b1;
    end

    wire [9:0] frame_half = animation_frame >> 1;
    wire [9:0] layer_ab_x = pix_x + animation_frame * 10'd6;
    wire [9:0] layer_a_y = pix_y + (animation_frame << 1);
    wire [9:0] layer_b_y = pix_y + animation_frame + frame_half;
    wire [9:0] layer_c_x = pix_x + animation_frame * 10'd5;
    wire [9:0] layer_c_y = pix_y + frame_half;
    wire [9:0] layer_d_x = pix_x + (animation_frame << 1);
    wire [9:0] layer_d_y = pix_y + (animation_frame >> 2);
    wire [9:0] layer_e_x = pix_x + frame_half;
    wire [9:0] layer_e_y = pix_y + animation_frame / 10'd6;

    wire checker_dither = pix_y[1] ^ pix_x[0];
    wire layer_a = (layer_ab_x[8] ^ layer_a_y[8]) & checker_dither;
    wire layer_b = (layer_ab_x[7] ^ layer_b_y[7]) & (~pix_y[0] ^ pix_x[1]);
    wire layer_c = layer_c_x[6] ^ layer_c_y[6];
    wire layer_d = layer_d_x[5] ^ layer_d_y[5];
    wire layer_e = (layer_e_x[4] ^ layer_e_y[4]) & checker_dither;

    // Use the example's palette for an all-low input, independent of the button.
    localparam [5:0] COLOR_A  = 6'b11_11_11;
    localparam [5:0] COLOR_B  = COLOR_A ^ 6'b00_11_10;
    localparam [5:0] COLOR_C  = COLOR_B & 6'b01_01_10;
    localparam [5:0] COLOR_DE = COLOR_C >> 1;

    wire [5:0] checker_rgb = layer_a ? COLOR_A :
                             layer_b ? COLOR_B :
                             layer_c ? COLOR_C :
                             (layer_d || layer_e) ? COLOR_DE : 6'b00_00_00;

    reg [5:0] rgb;
    always @* begin
        if (!video_active)
            rgb = 6'b00_00_00;
        else begin
            case (state)
                MEASURING, SHOW_RESULT: rgb = 6'b00_11_00; // Green cue
                RESULT: rgb = ink ? 6'b11_11_11 : 6'b00_00_01;
                FALSE_START: rgb = 6'b11_00_00;
                TIMEOUT: rgb = 6'b11_11_00;
                default: rgb = checker_rgb; // Idle or waiting
            endcase
        end
    end

    wire [1:0] red   = rgb[5:4];
    wire [1:0] green = rgb[3:2];
    wire [1:0] blue  = rgb[1:0];
    assign uo_out = {hsync, blue[0], green[0], red[0], vsync, blue[1], green[1], red[1]};

    assign uio_out = {4'b0000, state == TIMEOUT, state == RESULT,
                      state == FALSE_START, cue_visible};
    assign uio_oe = 8'b0000_1111;

    wire _unused = &{ena, ui_in[7:1], uio_in, 1'b0};
endmodule

`default_nettype wire
