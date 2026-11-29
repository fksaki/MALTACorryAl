# MALTACorryAl
# Al 板(恒温槽の壁)を入れた MALTA2 テレスコープデータの Corryvreckan 解析

恒温槽を入れて測定するユーザーのために、MALTA2 テレスコープの reference plane (RP) の最適な距離を調べるための、解析の雛形です。
DUT の前後に金属板 (Al 板、恒温槽の壁に見立てたもの) を入れて、MALTA の位置 (C, AB) と板の条件 (厚さ, D) を変えて測定したデータを、
Corryvreckan (corry) で、**GBL と straightline の両方**で解析します。

## 1. 概要

MALTA の配置 (setup、`C<C>mm_AB<AB>mm`) ごとに、geometry (`geometry/<setup>/init.conf`) を、9 か所すべて用意済みです。アライメントは板なしの run で 1 回だけ行い、その結果を同じ位置の板あり run の解析に使い回します。
Al 板は geometry に入れないので、Al 板の条件 (厚さ, D) によらず geometry は MALTA の位置ごとに 1 つです。

```text
[1] 板なし run <A> でアライメントを作成 (geometry/<setup>/run<A>/ に保存)
  init.conf ─→ mask.conf ─→ prealign.conf ─→ align_<model>.conf ─→ align_dut_<model>.conf
       │            │              │                  │                      │
       ▼            ▼              ▼                  ▼                      ▼
  (出力先はすべて output/Al0mm_<setup>/<step>[_<model>]_run<A>.{root,log})

[2] 同じ配置の run <N> を解析 (板なし run A 自身、または板あり run B, C...)
  run<A>/align_dut_<model>.conf ──(geometry として読み込み)──▶ analysis
                                                                  │
                                                                  ▼
                                output/<plate>_<setup>/analysis_<model>_run<N>.{root,log}
```

## 2. ディレクトリ構成

```
MALTA2_Al_corry/
├── README.md
├── run_chain.sh                  mask → prealign → align → align_dut → analysis を順に実行する
├── paths_example.json            マシンごとのパスの雛形 (→ paths.json にコピーして編集)
├── paths.sh                      paths.json の読み込み
├── config/                       mask, prealign, align, align_dut, analysis
├── geometry/
│   └── C<C>mm_AB<AB>mm/init.conf   各 MALTA 位置の z 位置 (9 か所)
│       └── run<A>/               アライメントの結果
├── data/                         run_<番号>_<面の番号>.root を置く場所
└── output/                       corry の出力
    └── Al<t>mm_D<D>mm_C<C>mm_AB<AB>mm/        板の条件 + 位置ごと (板なしは Al0mm_C<C>mm_AB<AB>mm)
        ├── <step>[_<model>]_run<N>.root       step と run ごとの root
        └── <step>[_<model>]_run<N>.log        同じ名前のログ
```

## 3. 測定する配置

DUT を z = 0 として、RP は ±C、±(C+AB)、±(C+2AB) (A = B = AB)。Al 板は ±D。

| 記号 | 意味 | 値 |
|---|---|---|
| C | DUT - RP 間の距離 (DUT に一番近い RP まで) | 100, 125, 150 mm |
| AB | RP どうしの距離 (A = B) | 50, 100, 150 mm (200 mm が設置できる場合は 150 を 200 に) |
| D | DUT - Al 板の距離 | 25, 50, 75 mm |
| 板厚 | Al 板の厚さ | 板なし, 1, 3 mm |

MALTA の位置は、C × AB で **9 か所**。各位置で「板なし → 板あり (板厚 2 × D 3)」の **7 条件** (合計 63 条件)。

## 4. 事前準備

- 必要なソフトウェアは **bash, corry, ROOT** です。
- リポジトリを clone して、パスを設定します。

  ```
  git clone git@github.com:<ユーザー名>/<リポジトリ名>.git
  cd <リポジトリ名>
  cp paths_example.json paths.json   # 中身をそのマシンに合わせて編集 (git には入れない)
  ```

  | キー | 意味 |
  |---|---|
  | `env_setup` | 最初に source するスクリプト (ROOT の `thisroot.sh` など)。不要なら `""` |
  | `corry_bin` | corry の実行ファイル (`"corry"` なら PATH から探す) |
  | `root_bin` | root の実行ファイル |
  | `data_dir` | データの場所 (`--data-dir` の既定値) |
  | `plot_dir` | 図の置き場 (空ならリポジトリ内) |

- **パスの指定基準:** `paths.json` 内の相対パスは、リポジトリのルートディレクトリ（最上位階層）を基準とします。一時的に設定を変更したい場合は、実行時に環境変数（`CORRY_BIN`, `DATA_DIR` など）を指定して上書きできます。
- **入力データ形式:** MaltaDAQ で出力された ROOT ファイル（`run_<6桁のrun番号>_<プレーン番号>.root`）を `EventLoaderMALTA` モジュールで読み込みます。
- **プレーン番号と検出器の対応:** プレーン番号 `0`〜`6` は、ビーム上流から順に以下の検出器に対応します。
  - `0`: `MALTA2_0`
  - `1`: `MALTA2_1`
  - `2`: `MALTA2_2`
  - `3`: `DUT_MALTA2`
  - `4`: `MALTA2_3`
  - `5`: `MALTA2_4`
  - `6`: `MALTA2_5`

## 5. 解析の流れ

### 5.1 setup (geometry)

9 か所 (C = 100/125/150 mm × AB = 50/100/150 mm) の geometry は、`geometry/C<C>mm_AB<AB>mm/init.conf` に用意してあります。
z は、DUT = 0 として -(C+2AB), -(C+AB), -C, 0, +C, +(C+AB), +(C+2AB) です。

### 5.2 板なしの run で、マスクとアライメント

```
./run_chain.sh --setup C100mm_AB50mm --plate Al0mm --run 120
```

結果は `geometry/C100mm_AB50mm/run120/` (mask.conf, prealign.conf, align_<model>.conf, align_dut_<model>.conf) と `output/Al0mm_C100mm_AB50mm/`。

出力は `output/<plate>_<setup>/<step>[_<model>]_run<N>.root` (と同じ名前の `.log`) に出ます。

- `<plate>`: `--plate` で指定する出力フォルダの名前です。板なしは `Al0mm`、板ありは `Al1mm_D25mm` などです。log note の条件と合わせて書いてください。
- `<model>`: track_model で、`straightline` か `gbl` です。mask と prealign はトラックを使わないので、`<model>` は付きません。

### 5.3 同じ位置の run を解析

板なしの run (run 120):

```
./run_chain.sh --setup C100mm_AB50mm --plate Al0mm --align-run 120 --run 120 --steps analysis
```

板ありの run (run 121 = Al 1 mm, D = 25 mm など):

```
./run_chain.sh --setup C100mm_AB50mm --plate Al1mm_D25mm --align-run 120 --run 121 --steps analysis
```

- track_model は、既定で `straightline` と `gbl` の両方を流します (`--track-models gbl` で片方だけ)。
- 結果は `output/<plate>_<setup>/analysis_<model>_run<N>.root` に出ます。

### 5.4 run_chain.sh のオプション

| オプション | 意味 | 既定値 |
|---|---|---|
| `--setup` | 使う geometry の名前 (例: `C100mm_AB50mm`) | (必須) |
| `--plate` | 出力フォルダの前につける名前 (例: `Al0mm`, `Al1mm_D25mm`) | `Al0mm` |
| `--run` | 解析する run の番号 | (必須) |
| `--align-run` | 位置合わせの結果を使う (板なしの) run の番号 | `--run` と同じ |
| `--steps` | 実行するステップ (例: `analysis` だけ) | `"mask prealign align align_dut"` |
| `--events` | 読むイベント数 (config の `number_of_events` を上書き) | config の値 |
| `--track-models` | 使う track_model | `"straightline gbl"` |
| `--momentum` | GBL に使うビームの運動量 (例: `3GeV`) | config の `momentum` |
| `--data-dir` | データの場所 (`paths.json` の `data_dir` を、その場だけ上書き) | `paths.json` の値 |

GBL は、センサーの物質量 (`material_budget`) と運動量から多重散乱を見積もります。
`config/align.conf` と `config/analysis.conf` の `momentum` (今は 3 GeV) が、実際のビームと合っているかを、解析の前に確認してください。
