#!/bin/zsh
# One entry point for the lab workflow on macOS.
#
#   tools/dev.sh <stage> [exp]     exp: exp2 (default) | exp3 | exp5
#
#   tools/dev.sh status [exp]   what is installed, running and detected (no side effects)
#   tools/dev.sh sim [exp]      nvc simulation of the self-checking testbench
#   tools/dev.sh synth [exp]    Diamond in Docker -> tools/docker-diamond/out/<exp>_impl1.bit
#   tools/dev.sh flash [exp]    JTAG SRAM load onto the STEP-MXO2 V2 core board
#   tools/dev.sh all [exp]      sim, then synth, then flash; stops at the first failure
#
# Each stage prints a one-line RESULT. Logs go to tools/docker-diamond/out/,
# which is not tracked by git.
set -euo pipefail

cd "$(dirname "$0")/.."

step()  { printf '\n== %s ==\n' "$*"; }
fail()  { printf 'RESULT: FAILED (%s)\n' "$*"; exit 1; }
usage() { sed -n '3,10p' "$0"; exit 2; }

EXP_ARG=${2:-exp2}
case $EXP_ARG in
	exp2)
		EXP=code/exp2_pwm_breathing_led
		TOP=breathing_led_top
		TB=tb_breathing_led
		WAVE=breath.fst
		LDF=tools/docker-diamond/exp2.ldf
		LPF=$EXP/constraints/breathing_led.lpf
		BIT=tools/docker-diamond/out/exp2_impl1.bit
		;;
	exp3)
		EXP=code/exp3_traffic_light
		TOP=traffic_light_top
		TB=tb_traffic_light
		WAVE=traffic.fst
		LDF=tools/docker-diamond/exp3.ldf
		LPF=$EXP/constraints/traffic_light.lpf
		BIT=tools/docker-diamond/out/exp3_impl1.bit
		;;
	exp1)
		EXP=code/exp1_key_input
		TOP=lab1_keypad
		TB=tb_lab1_keypad
		WAVE=keys.fst
		LDF=tools/docker-diamond/exp1.ldf
		LPF=$EXP/constraints/lab1_keypad.lpf
		BIT=tools/docker-diamond/out/exp1_impl1.bit
		;;
	exp5)
		EXP=code/exp5_piano
		TOP=piano_top
		TB=tb_piano
		WAVE=piano.fst
		LDF=tools/docker-diamond/exp5.ldf
		LPF=$EXP/constraints/piano.lpf
		BIT=tools/docker-diamond/out/exp5_impl1.bit
		;;
	*) fail "unknown experiment "$EXP_ARG" (exp1 | exp2 | exp3 | exp5)" ;;
esac
OUT=tools/docker-diamond/out
mkdir -p "$OUT"

# nvc analyzes files in the order given, and a unit must come after every unit it
# names (entity work.x). Alphabetical glob order breaks this whenever a file
# alphabetically early depends on one later, so order by dependency instead.
order_sources() {
	python3 -I - "$@" <<'PY'
import re, sys
files = sys.argv[1:]
defines, refs = {}, {}
for f in files:
    text = open(f, encoding="utf-8", errors="replace").read()
    defines[f] = set(re.findall(r"\bentity\s+([A-Za-z][A-Za-z0-9_]*)\s+is", text, re.I))
    refs[f] = set(re.findall(r"\bentity\s+work\.([A-Za-z][A-Za-z0-9_]*)", text, re.I))
owner = {e: f for f, ds in defines.items() for e in ds}
order, done, pending = [], set(), list(files)
while pending:
    ready = [f for f in pending if {owner[r] for r in refs[f] if r in owner} <= done]
    if not ready:              # cycle or malformed file: keep going, let nvc report it
        order += pending
        break
    for f in ready:
        order.append(f); done.add(f); pending.remove(f)
print("\n".join(order))
PY
}

cmd_status() {
	step "tools"
	for t in nvc openfpgaloader docker python3; do
		if command -v "$t" >/dev/null 2>&1; then
			printf '  %-15s %s\n' "$t" "$(command -v "$t")"
		else
			printf '  %-15s MISSING\n' "$t"
		fi
	done
	step "docker"
	if docker info >/dev/null 2>&1; then
		echo "  daemon: running"
		if docker image inspect diamond-mxo2 >/dev/null 2>&1; then
			echo "  image diamond-mxo2: present"
		else
			echo "  image diamond-mxo2: MISSING (tools/docker-diamond/build-image.sh)"
		fi
	else
		echo "  daemon: NOT running (start Docker Desktop)"
	fi
	step "license"
	if [[ -s tools/docker-diamond/license/license.dat ]]; then
		echo "  license.dat: present ($(grep -c '^INCREMENT' tools/docker-diamond/license/license.dat) INCREMENT lines)"
	else
		echo "  license.dat: MISSING or empty (synthesis will fail)"
	fi
	step "board"
	if ioreg -p IOUSB -l -w0 | grep -q '"idVendor" = 1027'; then
		echo "  FTDI 0403:xxxx on USB bus: yes"
	else
		echo "  FTDI 0403:xxxx on USB bus: no (check core-board micro-USB port, data cable)"
	fi
}

cmd_sim() {
	step "simulate ($TB)"
	local rc=0
	( cd "$EXP" && rm -rf work && \
	  files=("${(@f)$(order_sources src/*.vhd "sim/$TB.vhd")}") && \
	  echo "analysis order: ${files[*]}" && \
	  nvc -a "${files[@]}" -e "$TB" -r --wave=$WAVE ) > "$OUT/sim.log" 2>&1 || rc=$?
	grep -E 'FAIL:|Failure|Fatal|TIMEOUT' "$OUT/sim.log" | cut -c1-200 | sed 's/^/  /' || true
	printf '  PASS %s, FAIL %s\n' "$(grep -c 'PASS:' "$OUT/sim.log" || true)" "$(grep -c 'FAIL:' "$OUT/sim.log" || true)"
	[[ $rc -eq 0 ]] || fail "simulation, see $OUT/sim.log"
	step "VHDL-93 analysis (what a lab tool with an older default would accept)"
	( cd "$EXP" && \
	  files=("${(@f)$(order_sources src/*.vhd "sim/$TB.vhd")}") && \
	  nvc --std=1993 --work=work93 -a "${files[@]}" -e "$TB" ) > "$OUT/sim93.log" 2>&1 \
		|| fail "VHDL-93 analysis, see $OUT/sim93.log"
	rm -f "$EXP/work93.dat"
	echo "RESULT: OK (waveform: $EXP/$WAVE)"
}

# Every source file must be in the Diamond project, and every top-level port must
# have a pin in the constraint file. Both mistakes otherwise surface only after a
# full synthesis run.
check_project() {
	python3 -I - "$EXP/src" "$LDF" "$EXP/src/$TOP.vhd" "$LPF" <<'PY'
import os, re, sys
src_dir, ldf, top, lpf = sys.argv[1:5]
problems = []
listed = {os.path.basename(m) for m in re.findall(r'<Source name="src/([^"]+)"', open(ldf, encoding="utf-8").read())}
on_disk = {f for f in os.listdir(src_dir) if f.endswith(".vhd")}
for f in sorted(on_disk - listed):
    problems.append(f"{f} exists in src/ but is not listed in {ldf}")
for f in sorted(listed - on_disk):
    problems.append(f"{ldf} lists {f}, which is not in src/")

text = open(top, encoding="utf-8").read()
entity = re.search(r"entity\s+\w+\s+is(.*?)end\s+entity", text, re.S | re.I).group(1)
ports = set(re.findall(r"^\s*([A-Za-z][A-Za-z0-9_]*)\s*:\s*(?:in|out)\b", entity, re.M | re.I))
constrained = {re.sub(r"\[\d+\]", "", n) for n in re.findall(r'LOCATE COMP "([^"]+)"', open(lpf, encoding="utf-8").read())}
for p in sorted(ports - constrained):
    problems.append(f"top-level port {p} has no LOCATE COMP entry in {lpf}")
for c in sorted(constrained - ports):
    problems.append(f"{lpf} constrains {c}, which is not a port of the top level")

if problems:
    print("\n".join("  " + p for p in problems))
    sys.exit(1)
print(f"  project consistent: {len(on_disk)} sources in the project, {len(ports)} ports all constrained")
PY
}

cmd_synth() {
	step "check project files"
	check_project || fail "project files"
	step "synthesize, place and route (Diamond in Docker)"
	tools/docker-diamond/run-synth.sh "$EXP_ARG" > "$OUT/synth.log" 2>&1 || fail "synthesis, see $OUT/synth.log"
	[[ -s "$BIT" ]] || fail "no bitstream produced, see $OUT/synth.log"
	step "reports"
	local latch warnings
	latch=$(grep -i "latch" "$OUT/synthesis.log" | grep -v -c "Duplicate register/latch removal" || true)
	warnings=$(grep -c '^WARNING' "$OUT/synthesis.log" || true)
	printf '  latch mentions other than register merging: %s\n' "$latch"
	printf '  synthesis warnings: %s\n' "$warnings"
	grep '^WARNING' "$OUT/synthesis.log" | cut -c1-170 | sed 's/^/    /' || true
	grep -E "Number of SLICEs|Number of LUT4s|Number of PIO sites used|Number of register bits" "$OUT"/*.mrp \
		| sed -E 's/^.*mrp:/  /' | head -4 || true
	[[ "$latch" -eq 0 ]] || fail "latch inferred, see $OUT/synthesis.log"
	echo "RESULT: OK ($BIT, $(stat -f %z "$BIT") bytes)"
}

cmd_flash() {
	[[ -s "$BIT" ]] || fail "no bitstream at $BIT (run: tools/dev.sh synth)"
	step "flash (JTAG, SRAM)"
	tools/docker-diamond/flash-mac.sh "$BIT" > "$OUT/flash.log" 2>&1 || { tail -5 "$OUT/flash.log"; fail "flash, see $OUT/flash.log"; }
	echo "RESULT: OK (the design is in SRAM; it is lost when the board loses power)"
}

case "${1:-}" in
	status) cmd_status ;;
	sim)    cmd_sim ;;
	synth)  cmd_synth ;;
	flash)  cmd_flash ;;
	all)    cmd_sim; cmd_synth; cmd_flash ;;
	*)      usage ;;
esac
