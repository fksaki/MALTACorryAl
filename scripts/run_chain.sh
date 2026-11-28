#!/usr/bin/env bash
# corry の解析をまとめて流す: prealign → align → analysis
#
# 使い方:
#   # 1) setup (MALTA 位置) の geometry を用意する: 既存の geometry フォルダをコピーして z を書き換える
#   cp -r geometry/Al_C100mm_AB50mm geometry/Al_C125mm_AB100mm   # 中の init.conf の z (EDIT の行) を直す
#
#   # 2) 板なしの run でアライメント
#   scripts/run_chain.sh --setup Al_C100mm_AB50mm --run 120 --steps "prealign align"
#
#   # 3) 同じ位置の run を解析 (アライメントは --align-run 120 を使い回す)
#   scripts/run_chain.sh --setup Al_C100mm_AB50mm --align-run 120 --run 121 --steps analysis
#
#
# オプション:
#   --setup NAME        geometry/NAME/ の名前 (必須)
#   --run N             解析する run 番号 (prealign/align ではアライメントに使う run)
#   --align-run A       アライメントに使った run (省略すると --run と同じ)
#   --steps "..."       prealign align analysis から選ぶ (既定: "prealign align")
#   --events N          処理するイベント数 (省略すると config の値)
#   --data-dir DIR      データの場所 (省略すると paths.json の data_dir)
#   --track-models "…"  analysis の track_model (既定: "straightline gbl")
#   --momentum P        ビーム運動量 (例: 3GeV)。Tracking4D.momentum を上書き
#
# 結果: output/<setup>/run<N>/<step>/ に root とログ。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALPLATE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"   # リポジトリの一番上
# shellcheck disable=SC1091
source "$ALPLATE_DIR/common/paths.sh"

SETUP="" ; RUN="" ; ALIGN_RUN="" ; STEPS="prealign align" ; EVENTS=""
TRACK_MODELS="straightline gbl" ; MOMENTUM=""
usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "${BASH_SOURCE[0]}"; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --setup)         SETUP="$2"; shift 2 ;;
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

CFG="$ALPLATE_DIR/config"
A="${ALIGN_RUN:-$RUN}"                      # アライメントに使った run
GEO_DIR="$ALPLATE_DIR/geometry/$SETUP/run${A}"
OUT_BASE="$ALPLATE_DIR/output/$SETUP"

need_run() { [ -n "$RUN" ] || { echo "--run が必要です" >&2; exit 1; }; }

# corry を流す。ログを出力先に残す。終了時にクラッシュすることがあるので、非ゼロでも警告だけにする。
run_corry() {   # run_corry OUT_DIR config.conf [-o ...]
  local out="$1"; shift
  mkdir -p "$out"
  echo "=== corry $*"
  if ! "$CORRY_BIN" -c "$@" 2>&1 | tee "$out/corry.log"; then
    echo "警告: corry が非ゼロで終了しました。結果を書き終えたあとのクラッシュなら、結果を確認して続けてください: $out/corry.log" >&2
  fi
}

opt_events() { if [ -n "$EVENTS" ]; then echo "-o" "number_of_events=$EVENTS"; fi; }
opt_momentum() { if [ -n "$MOMENTUM" ]; then echo "-o" "Tracking4D.momentum=$MOMENTUM"; fi; }

step_prealign() {
  need_run
  [ -f "$ALPLATE_DIR/geometry/$SETUP/init.conf" ] || { echo "geometry/$SETUP/init.conf がありません。既存の geometry フォルダをコピーして作ってください" >&2; exit 1; }
  mkdir -p "$GEO_DIR"
  [ -f "$GEO_DIR/init.conf" ] || cp "$ALPLATE_DIR/geometry/$SETUP/init.conf" "$GEO_DIR/init.conf"
  local out="$OUT_BASE/run${A}/prealign"
  # shellcheck disable=SC2046
  run_corry "$out" "$CFG/prealign.conf" \
    -o detectors_file="$GEO_DIR/init.conf" \
    -o detectors_file_updated="$GEO_DIR/prealigned.conf" \
    -o output_directory="$out" -o histogram_file=prealign.root \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(opt_events)
}

step_align() {
  need_run
  [ -f "$GEO_DIR/prealigned.conf" ] || { echo "prealigned.conf がありません。先に prealign を流してください: $GEO_DIR" >&2; exit 1; }
  local out="$OUT_BASE/run${A}/align"
  # shellcheck disable=SC2046
  run_corry "$out" "$CFG/align.conf" \
    -o detectors_file="$GEO_DIR/prealigned.conf" \
    -o detectors_file_updated="$GEO_DIR/aligned.conf" \
    -o output_directory="$out" -o histogram_file=align.root \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(opt_events)
}

step_analysis() {
  need_run
  [ -f "$GEO_DIR/aligned.conf" ] || { echo "aligned.conf がありません。先に align を流してください: $GEO_DIR" >&2; exit 1; }
  local m out
  for m in $TRACK_MODELS; do
    out="$OUT_BASE/run${RUN}/analysis_${m}"
    # shellcheck disable=SC2046
    run_corry "$out" "$CFG/analysis.conf" \
      -o detectors_file="$GEO_DIR/aligned.conf" \
      -o output_directory="$out" -o histogram_file="analysis_${m}.root" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$RUN" \
      -o Tracking4D.track_model="$m" \
      $(opt_events) $(opt_momentum)
  done
}

for s in $STEPS; do
  case "$s" in
    prealign) step_prealign ;;
    align)    step_align ;;
    analysis) step_analysis ;;
    *) echo "不明なステップ: $s (prealign align analysis)" >&2; exit 1 ;;
  esac
done
echo "完了: $OUT_BASE"