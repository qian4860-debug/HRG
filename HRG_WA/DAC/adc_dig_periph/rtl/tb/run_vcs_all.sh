#!/usr/bin/env bash
# Reproducible VCS O-2018.09-SP2 front-end regression used in aq_pipeline.
# Compile flags follow /mnt/data/anqi/202610acc/1channel/IC/vcs/Makefile:
#   -cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64 -notice
#   -debug_acc+all -j8 -timescale=1ns/1ps -sverilog -rdynamic -fgp
#   optional Verdi novas.tab/pli.a +vcs+lic+wait
# Usage: bash rtl/tb/run_vcs_all.sh [work_dir]
set -uo pipefail
SRC_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${1:-$SRC_DIR/../work_final}"
mkdir -p "$WORK_DIR"
if [ -f /home/anqi/workspace/anqi/dsh/env.sh ]; then
    # shellcheck disable=SC1091
    source /home/anqi/workspace/anqi/dsh/env.sh >/dev/null 2>&1 || true
fi
VCSOPTS=(-cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64
         -notice -debug_acc+all -j8 -timescale=1ns/1ps -sverilog -rdynamic -fgp
         +vcs+lic+wait +incdir+$SRC_DIR/inc +incdir+$SRC_DIR/core)
if [ -n "${VERDI_HOME:-}" ] && [ -f "$VERDI_HOME/share/PLI/VCS/LINUX64/novas.tab" ]; then
    VCSOPTS+=(-P "$VERDI_HOME/share/PLI/VCS/LINUX64/novas.tab"
              "$VERDI_HOME/share/PLI/VCS/LINUX64/pli.a")
fi
overall=0

compile_run() {
    local name="$1"; shift
    local top="$1"; shift
    local d="$WORK_DIR/$name"
    rm -rf "$d"; mkdir -p "$d"
    (
        cd "$d" || exit 2
        vcs "${VCSOPTS[@]}" "$@" -top "$top" -l compile.log > compile.out 2>&1
        rc=$?
        echo "VCS_RC=$rc"
        if [ $rc -ne 0 ]; then
            grep -n -E 'Error-|Error:|Syntax error|Undefined' compile.out | head -30
            exit $rc
        fi
        if [ "$name" = "vectors" ]; then
            ./simv +VDIR="$SRC_DIR/../vectors/regression" -l sim.log > sim.out 2>&1
        else
            ./simv -l sim.log > sim.out 2>&1
        fi
        rc=$?
        echo "SIM_RC=$rc"
        exit $rc
    )
}

echo "=== vectors (12 MATLAB-frozen cases, both chips) ==="
mapfile -t CORE < <(find "$SRC_DIR/core" -name '*.v' | sort)
mapfile -t RX < <(find "$SRC_DIR/rx_fpga" -name '*.v' | sort)
compile_run vectors tb_pipe_adc_dig_top "${CORE[@]}" "${RX[@]}" "$SRC_DIR/tb/tb_pipe_adc_dig_top.sv"
rc=$?; [ $rc -ne 0 ] && overall=1
grep -E '^\[VEC\]|SCOREBOARD|ALL_VECTORS_PASS|FAIL' "$WORK_DIR/vectors/sim.out" | tail -18

echo "=== SPI new 202610acc version (2-byte frame, async FIFO CDC, 1000 trials) ==="
compile_run spi_cdc tb_spi_cdc_stress \
    "$SRC_DIR/core/adc_cfg_spi_top.v" \
    "$SRC_DIR/core/spi_202610acc_new/spiRegSlave.v" \
    "$SRC_DIR/core/spi_202610acc_new/rwRegPG2.v" \
    "$SRC_DIR/core/spi_202610acc_new/asyncFifo.v" \
    "$SRC_DIR/core/spi_202610acc_new/fifoTPRAM.v" \
    "$SRC_DIR/core/spi_202610acc_new/wCtlr.v" \
    "$SRC_DIR/core/spi_202610acc_new/rCtrl.v" \
    "$SRC_DIR/tb/tb_spi_cdc_stress.sv"
rc=$?; [ $rc -ne 0 ] && overall=1
grep -E 'SPI_202610ACC_NEW|SPI_CDC_STRESS' "$WORK_DIR/spi_cdc/sim.out" | tail -4

echo "=== Upstream 202610acc new-SPIRegSlave readOutByteCnt/112-bit MSB-aligned frame scoreboard ==="
compile_run spi_upstream_frame tb_spi_frame \
    "$SRC_DIR/core/spi_202610acc_new/spiRegSlave.v" \
    "$SRC_DIR/tb/tb_spi_frame_202610acc.v"
rc=$?; [ $rc -ne 0 ] && overall=1
grep -E '^\[SCB\]|ALL SCOREBOARDS' "$WORK_DIR/spi_upstream_frame/sim.out" | tail -8

echo "=== RX loopback: exhaustive codec + PN9/PN23 BER ==="
compile_run rx_loopback tb_rx_loopback_bist \
    "$SRC_DIR/core/adc_emi_scrambler.v" "$SRC_DIR/rx_fpga/adc_rx_descrambler.v" \
    "$SRC_DIR/core/adc_bist_patgen.v" "$SRC_DIR/rx_fpga/adc_rx_prbs_chk.v" \
    "$SRC_DIR/tb/tb_rx_loopback_bist.sv"
rc=$?; [ $rc -ne 0 ] && overall=1
grep -E '^\[RX\]|RX_LOOPBACK' "$WORK_DIR/rx_loopback/sim.out" | tail -8

echo "=== B8 FSM / B7 interface directed ==="
compile_run b8_b7_directed tb_b8_fsm_b7_if \
    "$SRC_DIR/core/adc_pwr_clk_ctrl_fsm.v" "$SRC_DIR/core/adc_out_if_formatter.v" \
    "$SRC_DIR/tb/tb_b8_fsm_b7_if.sv"
rc=$?; [ $rc -ne 0 ] && overall=1
grep -E '^\[B8\]|^\[B7\]|B8_B7_DIRECTED' "$WORK_DIR/b8_b7_directed/sim.out" | tail -8

echo "=== overall exit=$overall work=$WORK_DIR ==="
exit $overall
