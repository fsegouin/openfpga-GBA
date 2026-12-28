#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

RBF="$PROJECT_DIR/src/fpga/build/output_files/ap_core.rbf"
RBF_R="$PROJECT_DIR/pkg/Cores/fsegouin.GBATranslate/bitstream.rbf_r"

mkdir -p "$PROJECT_DIR/build_output"
echo "=== Starting Quartus build via Docker ==="
docker run --rm \
  -v "$PROJECT_DIR":/build \
  -w /build \
  raetro/quartus:21.1@sha256:817a783727492269d33aa98c903e8efc216e95d785ee76bfc8f426eddee98d0b \
  quartus_sh -t generate.tcl

# Quartus can exit successfully with timing violations. Keep the last passing
# package intact until the full multicorner report passes.
echo ""
"$SCRIPT_DIR/print_timing.sh" \
  "$PROJECT_DIR/src/fpga/build/output_files/ap_core.sta.summary" \
  "$PROJECT_DIR/build_output/reports/ap_core.sta.clock_summary.rpt" \
  | tee "$PROJECT_DIR/build_output/timing.txt"

echo "=== Timing passed, reversing bitstream ==="
python3 "$SCRIPT_DIR/reverse_bitstream.py" "$RBF" "$RBF_R"
echo "=== Done! ==="
echo "Bitstream: $RBF_R"
