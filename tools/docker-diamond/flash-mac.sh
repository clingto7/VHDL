#!/bin/zsh
# Program the STEP-MXO2 V2 core board from macOS over its on-board FT232H.
#
#   tools/docker-diamond/flash-mac.sh            # SRAM load of out/exp2_impl1.bit
#   tools/docker-diamond/flash-mac.sh other.bit  # another bitstream
#
# Uses openFPGALoader's built-in board definition "step-mxo2_v2"
# (cable ft232 = FTDI 0403:6014, FPGA LCMXO2-4000HC-4MG132C).
#
# No sudo is needed. macOS's own FTDI driver exposes the chip as a serial port
# (/dev/cu.usbserial-*) but does not stop libftdi from using it, so nothing has
# to be unloaded or stopped. Verified 2026-11-29 on macOS 26.5.1,
# openFPGALoader 1.2.0.
#
# SRAM load only: the design is lost when the board loses power. Writing to the
# board's internal flash needs a .jed file, which the current build does not
# produce yet.
#
# Console output is appended to out/flash.log.
set -uo pipefail

BIT=${1:-out/exp2_impl1.bit}
BIT=${BIT:A}	# resolve to an absolute path while the caller's cwd still applies
LOG=out/flash.log
BOARD=step-mxo2_v2

cd "$(dirname "$0")"
mkdir -p out

{
	echo "=== flash-mac $(date '+%F %T') ==="
	if [[ ! -f "$BIT" ]]; then
		echo "bitstream not found: $BIT"
		exit 1
	fi
	if ! ioreg -p IOUSB -l -w0 | grep -q '"idVendor" = 1027'; then
		echo "no FTDI (0403:xxxx) device on the USB bus"
		echo "check: board power LED, data-capable micro-USB cable, port"
		exit 1
	fi
	echo "bitstream: $BIT ($(stat -f %z "$BIT") bytes)"

	if ! openfpgaloader -b "$BOARD" --detect 2>&1; then
		echo "RESULT: FAILED (FPGA not detected over JTAG)"
		exit 3
	fi
	if openfpgaloader -b "$BOARD" "$BIT" 2>&1; then
		echo "RESULT: loaded to SRAM"
		exit 0
	fi
	echo "RESULT: FAILED (load)"
	exit 4
} 2>&1 | tee -a "$LOG"
