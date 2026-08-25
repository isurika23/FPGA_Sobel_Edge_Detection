#!/usr/bin/env bash
#=====================================================================
# run_icarus.sh - run the whole verification suite with open-source
#                 tools (Icarus Verilog + Python/NumPy), no Vivado
#                 licence required.
#
#   cd sobel_edge_detection
#   bash scripts/run_icarus.sh
#=====================================================================
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
WORK=$ROOT/sim_work
mkdir -p "$WORK"
cd "$WORK"

RTL="$ROOT/rtl"
SIM="$ROOT/sim"
fail=0

run () {                       # run <name> <sources...>
    local name=$1; shift
    echo
    echo "=============================================================="
    echo " $name"
    echo "=============================================================="
    if ! iverilog -g2012 -o "$name.vvp" "$@" ; then
        echo "COMPILE ERROR in $name"; fail=1; return
    fi
    vvp "$name.vvp" | tee "$name.log"
    grep -q "FAILURE" "$name.log" && fail=1
}

run tb_sobel_core     "$SIM/tb_sobel_core.v"     "$RTL/sobel_core.v"
run tb_window_3x3     "$SIM/tb_window_3x3.v"     "$RTL/window_3x3.v" "$RTL/line_buffer.v"
run tb_ov7670_capture "$SIM/tb_ov7670_capture.v" "$RTL/ov7670_capture.v"
run tb_sccb_master    "$SIM/tb_sccb_master.v"    "$RTL/sccb_master.v"
run tb_vga_timing     "$SIM/tb_vga_timing.v"     "$RTL/vga_timing.v"
run tb_test_pattern   "$SIM/tb_test_pattern.v"   "$RTL/test_pattern_gen.v"

#--------------------------------------------------------------------
# Image-level check against the NumPy golden model
#--------------------------------------------------------------------
echo
echo "=============================================================="
echo " Whole-image check vs. the NumPy reference (64x64)"
echo "=============================================================="
python3 "$ROOT/scripts/gen_test_image.py"  --width 64 --height 64 --out test_image.mem
python3 "$ROOT/scripts/sobel_reference.py" --input test_image.mem \
        --width 64 --height 64 --threshold 60
iverilog -g2012 -o tb_image_pipeline.vvp \
    "$SIM/tb_image_pipeline.v" "$RTL/window_3x3.v" "$RTL/line_buffer.v" "$RTL/sobel_core.v"
vvp tb_image_pipeline.vvp
python3 "$ROOT/scripts/compare_output.py" --width 64 --height 64 || fail=1

#--------------------------------------------------------------------
# Full-system integration test (uses the primitive stubs)
#--------------------------------------------------------------------
run tb_top_system      "$SIM/tb_top_system.v"      "$SIM/xilinx_stubs_icarus.v" "$RTL"/*.v
run tb_top_testpattern "$SIM/tb_top_testpattern.v" "$SIM/xilinx_stubs_icarus.v" "$RTL"/*.v

echo
echo "=============================================================="
if [ $fail -eq 0 ]; then
    echo " VERIFICATION SUITE: ALL PASSED"
else
    echo " VERIFICATION SUITE: FAILURES PRESENT"
fi
echo " logs and outputs are in $WORK"
echo "=============================================================="
exit $fail
