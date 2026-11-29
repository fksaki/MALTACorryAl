#!/usr/bin/env bash
# paths.json (キーと文字列だけの単純な JSON) を読んで、環境変数にする。jq は不要。
#   使い方: source paths.sh
# 環境変数 (ENV_SETUP, CORRY_BIN, ROOT_BIN, DATA_DIR, PLOT_DIR) を先に設定しておくと、その値が優先される。

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # このファイルがある場所 = リポジトリの一番上
PATHS_JSON="${PATHS_JSON:-$REPO_ROOT/paths.json}"

if [ ! -f "$PATHS_JSON" ]; then
  echo "paths.json がありません。次を実行して、中身を編集してください:" >&2
  echo "  cp $REPO_ROOT/paths_example.json $REPO_ROOT/paths.json" >&2
  return 1 2>/dev/null || exit 1
fi

json_get() {  # json_get KEY  ->  値 (なければ空)
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$PATHS_JSON" | head -n1
}

# 相対パスは、リポジトリの一番上から見たものとして絶対パスにする
abs_path() {
  case "$1" in
    "")  echo "" ;;
    /*)  echo "$1" ;;
    *)   echo "$REPO_ROOT/$1" ;;
  esac
}

ENV_SETUP="${ENV_SETUP:-$(json_get env_setup)}"
CORRY_BIN="${CORRY_BIN:-$(json_get corry_bin)}"
ROOT_BIN="${ROOT_BIN:-$(json_get root_bin)}"
DATA_DIR="$(abs_path "${DATA_DIR:-$(json_get data_dir)}")"
PLOT_DIR="$(abs_path "${PLOT_DIR:-$(json_get plot_dir)}")"

# 環境設定のスクリプト (ROOT や corry の setup) を読み込む。
# こうしたスクリプトは、値の入っていない変数を使うことがある。呼び出し元が set -u (未設定の変数をエラーにする)
# にしていると、そこで止まってしまうので、読み込む間だけ set -u を外して、あとで元に戻す。
if [ -n "$ENV_SETUP" ]; then
  _had_u=0; case $- in *u*) _had_u=1 ;; esac
  set +u
  # shellcheck disable=SC1090
  source "$ENV_SETUP"
  [ "$_had_u" = 1 ] && set -u
  unset _had_u
fi