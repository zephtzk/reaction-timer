<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

This one-button reaction timer measures how quickly the user presses a button after the VGA screen turns green. The design generates a 640 × 480 image from a 25.175 MHz pixel clock.

Press and release the button (in[0]) to arm a round. An 8-bit LFSR selects a delay of 640–1,270 ms. When the delay expires, the screen turns green at the start of the next VGA frame and the timer starts. The next debounced button press freezes the result, which appears on the following frame as four white digits on a blue background. The result is in milliseconds, with 10 ms resolution. For example, 0230 means 230 ms. False starts detected before the cue would give a red screen, while no response within 2.55 s would give a yellow screen.

A result, false start, or timeout stays on screen until the player presses the button to start another round.

## How to test

1. Connect the TinyVGA Pmod to the dedicated output header (uo_out) and connect it to a VGA monitor.
2. Connect an active-high pushbutton to ui_in[0]. Verify that the input reads low when released and high when pressed. If using a Tiny Tapeout demo board, select its external-input mode for a wired button.
3. Set the project clock to 25,175,000 Hz. With the button released, assert rst_n low for several clock cycles, then release reset and check that the screen is grey.
4. Press and release the button once. Wait for the screen to turn green, then press again. Check that the screen shows a four-digit result on a blue background.
5. Start another round and press again while the screen is still grey. Check that it turns red. Start a new round, wait for green, and leave the button untouched for more than 2.55 seconds. Check that the screen turns yellow.

## External hardware

1. Tiny Tapeout demo board or an equivalent setup that provides a 25.175 MHz project clock.
2. TinyVGA Pmod and a VGA monitor with a VGA cable.
3. One normally open pushbutton with a pull-down on ui_in[0]. Connect the button to the board's GPIO logic supply and share ground with the demo board.
