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
#   --real-data yes|no  実データなら yes、シミュレーションなら no (既定: yes)。EventLoaderMALTA.real_data を上書き

# 入出力ファイルの場所 (--help には出ない):
#   geometry/<setup>/init.conf                       入力 (z 位置)
#   geometry/<setup>/run<A>/mask.conf                mask の結果 (マスクファイルを書き込んだ geometry)
#   geometry/<setup>/run<A>/prealign.conf            prealign の結果
#   geometry/<setup>/run<A>/align_<model>.conf       align の結果
#   geometry/<setup>/run<A>/align_dut_<model>.conf   align_dut の結果 (あれば analysis はこちらを使う)
#   output/<plate>_<setup>/<step>[_<model>]_run<N>.root   step と run ごとの root (同じ名前で .log も)
#     <plate>_<setup> の例: Al1mm_D25mm_C100mm_AB50mm (板なしは Al0mm_C100mm_AB50mm)

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "${BASH_SOURCE[0]}"; exit 1; }

case "${1:-}" in -h|--help) usage ;; esac

# shellcheck disable=SC1091
source "$REPO_DIR/paths.sh"

SETUP="" ; PLATE="Al0mm" ; RUN="" ; ALIGN_RUN="" ; STEPS="mask prealign align align_dut" ; EVENTS=""
TRACK_MODELS="straightline gbl" ; MOMENTUM="" ; REAL_DATA="yes"

while [ $# -gt 0 ]; do
  case "$1" in
    --setup)         SETUP="$2"; shift 2 ;;
    --plate)         PLATE="$2"; shift 2 ;;
    --run)           RUN="$2"; shift 2 ;;
    --align-run)     ALIGN_RUN="$2"; shift 2 ;;
    --steps)         STEPS="$2"; shift 2 ;;
    --events)        EVENTS="$2"; shift 2 ;;
    --data-dir)      DATA_DIR="$2"; shift 2 ;;      # paths.json の data_dir を上書き
    --track-models)  TRACK_MODELS="$2"; shift 2 ;;
    --momentum)      MOMENTUM="$2"; shift 2 ;;
    --real-data|--real_data) REAL_DATA="$2"; shift 2 ;;   # yes か no。EventLoaderMALTA.real_data を上書き
    -h|--help)       usage ;;
    *) echo "不明なオプション: $1" >&2; usage ;;     # 知らないオプションは、使い方を出して終了
  esac
done

case "$REAL_DATA" in yes|no) ;; *) echo "--real-data は yes か no で指定してください (今: $REAL_DATA)" >&2; exit 1 ;; esac

[ -n "$SETUP" ] || usage                                                          # --setup は必須
[ -n "$RUN" ] || [ -n "$ALIGN_RUN" ] || { echo "--run が必要です" >&2; exit 1; }   # --run (か --align-run) は必須
RUN="${RUN:-$ALIGN_RUN}"      # --run が無ければ、--align-run と同じにする

# パス
CFG="$REPO_DIR/config"                          # corry の設定ファイル (mask.conf など) の場所
A="${ALIGN_RUN:-$RUN}"                          # アライメントに使った run (--align-run が無ければ --run と同じ)
INIT="$REPO_DIR/geometry/$SETUP/init.conf"      # 入力の geometry (自分で書いた z 位置)
GEO_DIR="$REPO_DIR/geometry/$SETUP/run${A}"     # アライメントの結果 (mask.conf など) を置く場所
COND_DIR="$REPO_DIR/output/${PLATE}_${SETUP}"   # 出力フォルダ (板の条件 + MALTA 位置)。root と log はここに並ぶ

# アライメント系のステップ (mask, prealign, align, align_dut) は、板なしの run で流す約束。
# --plate が Al0mm 以外だったら、注意を出す (止めはしない)。
case " $STEPS " in
  *" mask "*|*" prealign "*|*" align "*|*" align_dut "*)
    [ "$PLATE" = "Al0mm" ] || echo "注意: mask / prealign / align / align_dut は板なし (--plate Al0mm) の run で流す想定です (今の --plate: $PLATE)" >&2 ;;
esac

# corry を 1 回流す関数。
#   使い方: run_corry <名前> <設定ファイル> [-o 項目=値 ...]
#     → output/<plate>_<setup>/analysis_gbl_run121.root と analysis_gbl_run121.log ができる。
run_corry() {
  local name="$1" conf="$2"; shift 2            # 名前と設定ファイルを取り出す。残りが追加の -o になる
  mkdir -p "$COND_DIR"                          # 出力フォルダを作る (無いと corry がエラーになる)
  echo "=== corry -c $conf -o output_directory=$COND_DIR -o histogram_file=$name.root $*"   # これから流す corry のコマンドを表示する
  # corry を実行して、画面に出ると同時に <名前>.log にも保存する (tee)。
  # corry は終了時にクラッシュすることがある。結果を書き終えた後なら問題ないので、
  # 失敗しても止めずに、警告だけを出す。
  if ! "$CORRY_BIN" -c "$conf" \
        -o output_directory="$COND_DIR" -o histogram_file="$name.root" \
        "$@" 2>&1 | tee "$COND_DIR/$name.log"; then
    echo "警告: corry が非ゼロで終了しました。結果を書き終えたあとのクラッシュなら、結果を確認して続けてください: $COND_DIR/$name.log" >&2
  fi
}

# 条件によって足す -o オプションを作る関数 (run_corry の最後に付ける)。
extra_opts() {
  [ -z "$EVENTS" ] || echo "-o number_of_events=$EVENTS"
  [ "$REAL_DATA" = "yes" ] || echo "-o EventLoaderMALTA.real_data=false"
  [ -z "$1" ] || [ -z "$MOMENTUM" ] || echo "-o Tracking4D.momentum=$MOMENTUM"
}

# 入力の geometry (init.conf) があるか確認する。無ければ、メッセージを出して終了。
need_init() { [ -f "$INIT" ] || { echo "$INIT がありません。geometry を用意してください" >&2; exit 1; }; }

step_mask() {
  need_init
  mkdir -p "$GEO_DIR"
  # shellcheck disable=SC2046
  run_corry "mask_run${A}" "$CFG/mask.conf" \
    -o detectors_file="$INIT" \
    -o detectors_file_updated="$GEO_DIR/mask.conf" \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(extra_opts "")
}

step_prealign() {
  need_init
  mkdir -p "$GEO_DIR"
  local in="$GEO_DIR/mask.conf"
  if [ ! -f "$in" ]; then                       # mask をまだ流していないとき
    echo "警告: mask.conf がありません。マスクなしの init.conf から prealign します (先に mask を流すのがおすすめ)" >&2
    in="$INIT"                                  # マスクなしの init.conf で代用する
  fi
  # shellcheck disable=SC2046
  run_corry "prealign_run${A}" "$CFG/prealign.conf" \
    -o detectors_file="$in" \
    -o detectors_file_updated="$GEO_DIR/prealign.conf" \
    -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
    $(extra_opts "")
}

step_align() {
  # 入力の prealign.conf が無ければ、先に prealign を流すよう伝えて終了する
  [ -f "$GEO_DIR/prealign.conf" ] || { echo "prealign.conf がありません。先に prealign を流してください: $GEO_DIR" >&2; exit 1; }
  local m
  for m in $TRACK_MODELS; do
    # shellcheck disable=SC2046
    run_corry "align_${m}_run${A}" "$CFG/align.conf" \
      -o detectors_file="$GEO_DIR/prealign.conf" \
      -o detectors_file_updated="$GEO_DIR/align_${m}.conf" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

step_align_dut() {
  local m
  for m in $TRACK_MODELS; do
    [ -f "$GEO_DIR/align_${m}.conf" ] || { echo "align_${m}.conf がありません。先に align を流してください: $GEO_DIR" >&2; exit 1; }
    # shellcheck disable=SC2046
    run_corry "align_dut_${m}_run${A}" "$CFG/align_dut.conf" \
      -o detectors_file="$GEO_DIR/align_${m}.conf" \
      -o detectors_file_updated="$GEO_DIR/align_dut_${m}.conf" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$A" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

step_analysis() {
  local m geo
  for m in $TRACK_MODELS; do
    geo="$GEO_DIR/align_dut_${m}.conf"
    [ -f "$geo" ] || geo="$GEO_DIR/align_${m}.conf"
    [ -f "$geo" ] || { echo "align_${m}.conf がありません。先に align を流してください: $GEO_DIR" >&2; exit 1; }
    # shellcheck disable=SC2046
    run_corry "analysis_${m}_run${RUN}" "$CFG/analysis.conf" \
      -o detectors_file="$geo" \
      -o EventLoaderMALTA.base_path="$DATA_DIR" -o EventLoaderMALTA.run_number="$RUN" \
      -o Tracking4D.track_model="$m" \
      $(extra_opts 1)
  done
}

# --steps で指定されたステップを、書かれた順に実行する。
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