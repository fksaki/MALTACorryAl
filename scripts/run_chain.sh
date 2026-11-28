#!/usr/bin/env bash
# corry の解析をまとめて行う: mask → prealign → align → align_dut → analysis
#
#   # 1) 板なし (Al0mm) の run で、ノイズマスク → アライメント
#   ./run_chain.sh --setup C100mm_AB50mm --plate Al0mm --run 120
#
#   # 2) 板なしの run の解析
#   ./run_chain.sh --setup C100mm_AB50mm --plate Al0mm --align-run 120 --run 120 --steps analysis
#
#   # 3) 板ありの run の解析 (アライメントは --align-run 120 を使い回す)
#   ./run_chain.sh --setup C100mm_AB50mm --plate Al1mm_D25mm --align-run 120 --run 121 --steps analysis
#
# オプション:
#   --setup NAME        geometry/NAME/ の名前 (必須　例: C100mm_AB50mm)
#   --plate NAME        Al板の厚さ、位置 (例: Al0mm, Al1mm_D25mm　既定: Al0mm)
#   --run N             run 番号
#   --align-run A       アライメントに使った run
#   --steps "..."       mask prealign align align_dut analysis から選ぶ (既定: "mask prealign align align_dut")
#   --track-models "…"  align / align_dut / analysis の track_model (既定: "straightline gbl")
#   --events N          処理するイベント数 (省略すると config の値)
#   --data-dir DIR      データの場所 (省略すると paths.json の data_dir)
#   --momentum P        ビーム運動量 (例: 3GeV)。Tracking4D.momentum を上書き
#
# ファイル:
#   geometry/<setup>/init.conf                       入力
#   geometry/<setup>/run<A>/mask.conf                mask の結果
#   geometry/<setup>/run<A>/prealign.conf            prealign の結果
#   geometry/<setup>/run<A>/align_<model>.conf       align の結果
#   geometry/<setup>/run<A>/align_dut_<model>.conf   align_dut の結果 (あれば analysis はこちらを使う)
#   output/<plate>_<setup>/<step>[_<model>]_run<N>/  step と run ごとのフォルダ。中に root, corry.log など
#     root の名前: <step>[_<model>]_run<N>.root
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# リポジトリの一番上 (このファイルが一番上にあっても、scripts/ の中にあっても動く)
if [ -f "$SCRIPT_DIR/common/paths.sh" ]; then REPO_DIR="$SCRIPT_DIR"; else REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"; fi
# shellcheck disable=SC1091
source "$REPO_DIR/common/paths.sh"

SETUP="" ; PLATE="Al0mm" ; RUN="" ; ALIGN_RUN="" ; STEPS="mask prealign align align_dut" ; EVENTS=""
TRACK_MODELS="straightline gbl" ; MOMENTUM=""
usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "${BASH_SOURCE[0]}"; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --setup)         SETUP="$2"; shift 2 ;;
    --plate)         PLATE="$2"; shift 2 ;;
    --run)           RUN="$2"; shift 2 ;;
    --align-run)     ALIGN_RUN="$2"; shift 2 ;;
    --steps)         STEPS="$2"; shift 2 ;;
    --events)        EVENTS="$2"; shift 2 ;;
    --data-dir)      DATA_DIR="$2"; shift 2 ;;
    --track-models)  TRACK_MODELS="$2"; shift 2 ;;
    --momentum)      MOMENTUM="$2"; shift 2 ;;
    -h|--help)       usage ;;
    *) echo "不明なオプション: $1" >&2; usage ;;
  esac
done
[ -n "$SETUP" ] || usage
[ -n "$RUN" ] || [ -n "$ALIGN_RUN" ] || { echo "--run が必要です" >&2; exit 1; }
RUN="${RUN:-$ALIGN_RUN}"

CFG="$REPO_DIR/config"
A="${ALIGN_RUN:-$RUN}"                      # アライメントに使った run
INIT="$REPO_DIR/geometry/$SETUP/init.conf"
GEO_DIR="$REPO_DIR/geometry/$SETUP/run${A}"
COND_DIR="$REPO_DIR/output/${PLATE}_${SETUP}"

# アライメント系のステップは、板なしの run で流す約束。違う名前なら注意する。
case " $STEPS " in
  *" mask "*|*" prealign "*|*" align "*|*" align_dut "*)
    [ "$PLATE" = "Al0mm" ] || echo "注意: mask / prealign / align / align_dut は板なし (--plate Al0mm) の run で流す想定です (今の --plate: $PLATE)" >&2 ;;
esac

# 出力フォルダ: output/<plate>_<setup>/<name>_run<N>   (name = step または step_model)
out_dir() { echo "$COND_DIR/$1_run$2"; }

# corry を流す。ログを出力先に残す。終了時にクラッシュすることがあるので、非ゼロでも警告だけにする。
run_corry() {   # run_corry OUT_DIR config.conf [-o ...]
  local out="$1"; shift
  mkdir -p "$out"
  echo "=== corry -c $*"
  if ! "$CORRY_BIN" -c "$@" 2>&1 | tee "$out/corry.log"; then
    echo "警告: corry が非ゼロで終了しました。結果を書き終えたあとのクラッシュなら、結果を確認して続けてください: $out/corry.log" >&2
  fi
}

# 追加の -o オプション (イベント数、運動量)
extra_opts() {
  [ -z "$EVENTS" ] || echo "-o number_of_events=$EVENTS"
  [ -z "$1" ] || [ -z "$MOMENTUM" ] || echo "-o Tracking4D.momentum=$MOMENTUM"
}

need_init() { [ -f "$INIT" ] || { echo "$INIT がありません。geometry を用意してください" >&2; exit 1; }; }

step_mask() {
  need_init
  mkdir -p "$GEO_DIR"
  local out; out="$(out_dir mask "$A")"
  # shellcheck disable=SC2046
  run_corry "$out" "$CFG/mask.conf" \
    -o detectors_file="$INIT" \
    -o detectors_file_updated="$GEO_DIR/masked.conf" \
    -o output_directory="$out" -o histogram_file="mask_run${A}.root" \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(extra_opts "")
}

step_prealign() {
  need_init
  mkdir -p "$GEO_DIR"
  local in="$GEO_DIR/masked.conf"
  if [ ! -f "$in" ]; then
    echo "警告: masked.conf がありません。マスクなしの init.conf から prealign します (先に mask を流すのがおすすめ)" >&2
    in="$INIT"
  fi
  local out; out="$(out_dir prealign "$A")"
  # shellcheck disable=SC2046
  run_corry "$out" "$CFG/prealign.conf" \
    -o detectors_file="$in" \
    -o detectors_file_updated="$GEO_DIR/prealign.conf" \
    -o output_directory="$out" -o histogram_file="prealign_run${A}.root" \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(extra_opts "")
}

step_align() {
  [ -f "$GEO_DIR/prealign.conf" ] || { echo "prealign.conf がありません。先に prealign を流してください: $GEO_DIR" >&2; exit 1; }
  local m out
  for m in $TRACK_MODELS; do
    out="$(out_dir "align_${m}" "$A")"
    # shellcheck disable=SC2046
    run_corry "$out" "$CFG/align.conf" \
      -o detectors_file="$GEO_DIR/prealign.conf" \
      -o detectors_file_updated="$GEO_DIR/align_${m}.conf" \
      -o output_directory="$out" -o histogram_file="align_${m}_run${A}.root" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

step_align_dut() {
  local m out
  for m in $TRACK_MODELS; do
    [ -f "$GEO_DIR/align_${m}.conf" ] || { echo "align_${m}.conf がありません。先に align を流してください: $GEO_DIR" >&2; exit 1; }
    out="$(out_dir "align_dut_${m}" "$A")"
    # shellcheck disable=SC2046
    run_corry "$out" "$CFG/align_dut.conf" \
      -o detectors_file="$GEO_DIR/align_${m}.conf" \
      -o detectors_file_updated="$GEO_DIR/align_dut_${m}.conf" \
      -o output_directory="$out" -o histogram_file="align_dut_${m}_run${A}.root" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

step_analysis() {
  local m out geo
  for m in $TRACK_MODELS; do
    geo="$GEO_DIR/align_dut_${m}.conf"
    [ -f "$geo" ] || geo="$GEO_DIR/align_${m}.conf"
    [ -f "$geo" ] || { echo "align_${m}.conf がありません。先に align を流してください: $GEO_DIR" >&2; exit 1; }
    out="$(out_dir "analysis_${m}" "$RUN")"
    # shellcheck disable=SC2046
    run_corry "$out" "$CFG/analysis.conf" \
      -o detectors_file="$geo" \
      -o output_directory="$out" -o histogram_file="analysis_${m}_run${RUN}.root" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$RUN" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

for s in $STEPS; do
  case "$s" in
    mask)      step_mask ;;
    prealign)  step_prealign ;;
    align)     step_align ;;
    align_dut) step_align_dut ;;
    analysis)  step_analysis ;;
    *) echo "不明なステップ: $s (mask prealign align align_dut analysis)" >&2; exit 1 ;;
  esac
done
echo "完了: $COND_DIR"