# MALTACorryAl
# MALTA2_Al_corry — Al 板(恒温槽の壁)を入れた MALTA2 テレスコープデータの Corryvreckan 解析

恒温槽を入れて測定するユーザーのために、MALTA2 テレスコープの reference plane (RP) の最適な距離を調べるための、解析の雛形です。
DUT の前後に金属板 (Al 板、恒温槽の壁に見立てたもの) を入れて、MALTA の位置 (C, AB) と板の条件 (厚さ, D) を変えて測定したデータを、
Corryvreckan (corry) で、**GBL と straightline の両方**で解析します。

## 1. 概要

MALTA の配置 (setup、`C<C>mm_AB<AB>mm`) ごとに、geometry (`geometry/<setup>/init.conf`) を、9 か所すべて用意済みです。アライメントは板なしの run で 1 回だけ行い、その結果を同じ位置の板あり run の解析に使い回します。
Al 板は geometry に入れないので、Al 板の条件 (厚さ, D) によらず geometry は MALTA の位置ごとに 1 つです。

```
geometry/<setup>/init.conf ─→ run<A>/mask.conf → run<A>/prealign.conf ─→ run<A>/align_<model>.conf ─→ 板あり run の解析にも使う
                                      (板なし run A でアライン)
結果: output/<plate>_<setup>/<step>[_<model>]_run<N>.root と .log (N = そのステップが読んだ run)
```

## 2. ディレクトリ構成

```
MALTA2_Al_corry/
├── README.md
├── run_chain.sh                  mask → prealign → align → align_dut → analysis を順に実行する
├── paths.example.json            マシンごとのパスの雛形 (→ paths.json にコピーして編集)
├── paths.sh                      paths.json の読み込み
├── config/                       mask, prealign, align, align_dut, analysis
├── geometry/
│   └── C<C>mm_AB<AB>mm/init.conf   各 MALTA 位置の z 位置 (9 か所)
│       └── run<A>/               アライメントの結果
├── macros/                       結果の図を作る ROOT マクロ (σ vs A=B など)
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

## 4. 前提

- 必要なソフトウェアは **bash, corry, ROOT** です。
- リポジトリを clone して、パスを設定します。

  ```
  git clone git@github.com:<ユーザー名>/<リポジトリ名>.git
  cd <リポジトリ名>
  cp paths.example.json paths.json   # 中身をそのマシンに合わせて編集 (git には入れない)
  ```

  | キー | 意味 |
  |---|---|
  | `env_setup` | 最初に source するスクリプト (ROOT の `thisroot.sh` など)。不要なら `""` |
  | `corry_bin` | corry の実行ファイル (`"corry"` なら PATH から探す) |
  | `root_bin` | root の実行ファイル |
  | `data_dir` | データの場所 (`--data-dir` の既定値) |
  | `plot_dir` | 図の置き場 (空ならリポジトリ内) |

  相対パスは、リポジトリの一番上から見たものです。環境変数 (`CORRY_BIN`, `DATA_DIR` など) で、その場だけ上書きできます。
- データ: MaltaDAQ の `run_<6桁の run 番号>_<面の番号>.root` (EventLoaderMALTA の形式)。
  面の番号 0..6 は、上流から `MALTA2_0, MALTA2_1, MALTA2_2, DUT_MALTA2, MALTA2_3, MALTA2_4, MALTA2_5` に対応する想定です (要確認)。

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