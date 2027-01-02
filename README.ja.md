# Survive（ベータ版）

🌐 [🇬🇧 English](README.md) · [🇷🇺 Русский](README.ru.md) · [🇨🇳 中文](README.zh.md) · **🇯🇵 日本語** · [🇫🇷 Français](README.fr.md) · [🇪🇸 Español](README.es.md) · [🇩🇪 Deutsch](README.de.md) · [🇮🇹 Italiano](README.it.md) · [🇵🇱 Polski](README.pl.md) · [🇰🇷 한국어](README.ko.md) · [🇸🇦 العربية](README.ar.md)

> 英語版ドキュメントの日本語訳です。コマンド・パス・ファイル名は原文のままです。

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz" title="Linux 版をダウンロード"><img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="56" height="56"></a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip" title="Windows 版をダウンロード"><img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="56" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-linux-x86_64.tar.gz"><img src="https://img.shields.io/badge/Linux_%E7%89%88%E3%82%92%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89-x86__64-1f6f43?style=for-the-badge&logo=linux&logoColor=white" alt="Linux 版をダウンロード"></a>
  &nbsp;
  <a href="https://github.com/BlackLynx1232/Survivegame/releases/latest/download/SurviveGame-windows-x86_64.zip"><img src="https://img.shields.io/badge/Windows_%E7%89%88%E3%82%92%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89-x86__64-0078d6?style=for-the-badge&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyBmaWxsPSIjZmZmZmZmIiByb2xlPSJpbWciIHZpZXdCb3g9IjAgMCAyNCAyNCIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48dGl0bGU%2BV2luZG93cyAxMTwvdGl0bGU%2BPHBhdGggZD0iTTAsMEgxMS4zNzdWMTEuMzcySDBaTTEyLjYyMywwSDI0VjExLjM3MkgxMi42MjNaTTAsMTIuNjIzSDExLjM3N1YyNEgwWm0xMi42MjMsMEgyNFYyNEgxMi42MjMiLz48L3N2Zz4%3D&logoColor=white" alt="Windows 版をダウンロード"></a>
</p>

> [!NOTE]
> **対応プラットフォーム：<img src="https://upload.wikimedia.org/wikipedia/commons/3/35/Tux.svg" alt="Linux" width="20" height="20"> と <img src="https://upload.wikimedia.org/wikipedia/commons/8/87/Windows_logo_-_2021.svg" alt="Windows" width="20" height="20">。** ポータブルパッケージにはビルド済みの Rust エンジンが含まれています（Windows 版はポータブル版 Ruby 3.3 ランタイムも同梱）。上のボタンからお使いのシステム用のアーカイブをダウンロードできます。

## 目次

- [クイックスタート](#クイックスタート)
- [ポータブルパッケージ](#ポータブルパッケージ)
- [操作](#操作)
- [ゲームプレイ](#ゲームプレイ)
- [セーブと永続化](#セーブと永続化)
- [レンダリングとパフォーマンス](#レンダリングとパフォーマンス)
- [設定とローカライズ](#設定とローカライズ)
- [プラットフォーム対応](#プラットフォーム対応)
- [開発](#開発)
- [環境変数](#環境変数)

## クイックスタート

**必要環境**

- **CRuby 3.3**（MRI）。JRuby や Java は不要です。
- **Rust エンジン**：Linux x86_64 用は `vendor/linux-x86_64/survive_engine.so` に同梱、またはローカルでビルド。
- **Python 3**（任意）：モブのナビゲーションモデルをバックグラウンド学習。
- **Vulkan**（任意）：GPU によるワールド描画。
- **GTK3 + Cairo**（Linux/BSD）：ネイティブ Cairo 描画用。

**起動**

```sh
bash bin/run          # Linux / macOS
bin\run.bat           # Windows
```

ランチャーは CRuby を探し、`rust_engine/target/release/` または `vendor/<os>-<arch>/` のエンジンを使い、足りない gem を Bundler で導入します。ライブラリ名は `survive_engine.so`、`survive_engine.dylib`/`.bundle`、`survive_engine.dll` です。

**エンジンのビルド**

```sh
bash bin/build-rust-engine        # Linux / macOS
bin\build-rust-engine.bat         # Windows
```

Rust（`cargo`）、C コンパイラ/リンカ（Ubuntu/Debian は `build-essential`、macOS は Xcode CLI tools、Windows は Visual Studio C++ ツール）、CRuby 開発ヘッダ、`libclang`（標準外なら `LIBCLANG_PATH`）が必要です。スクリプトは CRuby を明示選択し、`cc` が無い場合は別リンカへフォールバックし、ソースパスを `/build` にリマップしてバイナリに個人パスを残さず、コンパイラが無い場合は導入方法を表示します。

**Ruby gem の手動インストール**

```sh
bundle install
PATH="/usr/bin:/bin:$PATH" BUNDLE_PATH="$HOME/.local/share/gem/bundle/cruby/3.3.0" \
  /usr/bin/bundle3.3 install
```

## ポータブルパッケージ

```sh
bash bin/package-release           # Linux / macOS
bin\package-release.bat            # Windows
```

出力：

- `dist/SurviveGame-<os>-<arch>/` — そのまま配布できるフォルダ
- `dist/SurviveGame-<os>-<arch>.tar.gz` と `.zip`（Linux/macOS）
- `dist/SurviveGame-windows-<arch>/` と `.zip`（Windows）
- **デスクトップアプリ**：`SurviveGame`（Linux）、`SurviveGame.exe`（Windows）、`SurviveGame.app`（macOS バンドル：`Info.plist`、`AppIcon.icns`、`Contents/MacOS/SurviveGame`）。
- **ベンダー引擎**：`vendor/<os>-<arch>/` に Linux・Windows・macOS 用のビルド済みエンジンを配置。`bin/build-vendor`（Windows は `bin\build-vendor.bat`）で現在の OS 向けに更新し、CI `.github/workflows/vendor.yml` が全プラットフォームのエンジンとアプリを構築します。
- **Linux 上での Windows 版ビルド**：`bash bin/package-release-windows` が `dist/SurviveGame-windows-x86_64/` をクロスビルドし（同梱の `vendor/windows-x86_64/survive_engine.dll`、`SurviveGame.exe`、ポータブル Windows Ruby 3.3、Windows 用 gem）、`bash bin/run-wine` で Wine 経由で起動できます。 `bash bin/build-rust-engine-windows` は Linux 上で MinGW-w64（UCRT）を使って `vendor/windows-x86_64/survive_engine.dll` を再ビルドします。

パッケージにはアプリ（`lib`、`assets`、`locales`、`bin`、テスト、README、Gemfile）、Rust ソース、プラットフォーム用ビルド済みエンジン（`vendor/<os>-<arch>/`）、Ruby gem バンドル（`vendor/gems/`）が入ります。`.idea`、`.dsh`、`.vscode`、`.gigacode`、`.run` や `rust_engine/target` は含まれず、スクリプトは開発者のホームディレクトリパスが残っていないことを検査します。展開後は任意の場所で `bash bin/run`（または `bin\run.bat`）を実行できます。

パッケージはプラットフォーム固有です（エンジンとネイティブ gem は対象 OS/アーキテクチャと Ruby ABI 向けにビルド）。Linux/macOS は `bash bin/package-release`、Windows は `bin\package-release.bat` を対象 OS 上で実行します。

## 操作

| 操作 | キー |
| --- | --- |
| 移動（斜め含む） | `WASD` または矢印キー |
| 走る | `Alt` を押している間 |
| 採取 / 攻撃 / アイテム使用 | 近くの物体やモブを左クリック |
| 設置 / 点火 / 調理 / 乗船 / 食べる | 右クリック（プレイヤー上で長押しで食べる） |
| インベントリを開く | `E` |
| ホットバー選択 | クリックまたは `1`–`9` |
| 選択中の食べ物を食べる | `F` |
| 近くの茂みを採取 / 石を採掘 | `I` |
| 手元の資材で斧を作る | `C` |
| FPS カウンター（左上） | 常に表示 |
| カメラのズーム（最大で視野2倍） | `Z` またはマウスホイール |
| ポーズ / 操作設定 / ワールド一覧 | `Escape` |

ポーズメニューで操作を再割り当てできます（操作を選びラテン文字または数字を押す、`Escape` で取消）。既に使われているキーは入れ替えになります。矢印キーは常に移動に使えます。保存先は `$XDG_CONFIG_HOME/survive/controls.json`（または `~/.config/survive/controls.json`）。

## ゲームプレイ

### ワールドとモード

- **ワールド作成**：季節、月、時間帯、1日の長さ、季節の長さ、ワールドタイプ、資源・動物・敵の密度、ゲームモード、難易度、初期構造物（未点火の焚き火）、ボーナスチェスト、死亡時のインベントリ保持、ワールド名。
- **モード**：サバイバル、クリエイティブ、アドベンチャー。クリエイティブでは体力・満腹度が常に最大で、飢餓・溺死・気温ダメージ無効、ステータスバー非表示（無限インベントリは未実装）。アドベンチャーでは採取・狩り不可、自己防衛は可能。
- **シードと生成**：シードで地形と資源が決まり、同じシードでもワールド ID は別です。Rust が 8×8 チャンクを並列生成し、5×5 のアクティブ範囲（最大 256 チャンクのキャッシュ）を保持します。座標は ±1,000,000,000 まで。ゲーム内マップは生成 PNG プレビューと一致しません。
- **ワールド一覧**：SQLite `$XDG_DATA_HOME/survive/worlds.sqlite3`（または `~/.local/share/survive/worlds.sqlite3`）。削除時は状態・サブチャンク・プレビューを消し DB を圧縮します。

### 採取、動物、食料

- 茂みは 1 クリックでベリー、木は 5 クリックで木材とリンゴ、石は 5 クリックで石材（ツルハシありで 2 クリック）。進捗は保存されます。
- 鉄鉱石は石 2 と鉄 1 を産出。鉄のツルハシは 1 回で採掘。斧・ツルハシは動物へのダメージも増加。
- 大人しい動物は 1 秒ごとに動き、草を食べ、攻撃されると逃げます。3 クリックで生肉、ハサミで羊毛。生肉は満腹度 8、調理肉は 25 回復。
- 食事は回復した満腹度に応じて体力も回復。満腹度 ≥ 50 かつ体温が安全なら体力が徐々に回復。
- 成功した行動 40 回ごとに満腹度が 1 減少（歩行含む）。飢餓で体力が減ります。

### インベントリとクラフト

`E` で 3 パネルを開きます：左はレシピ帳、中央は 3×3 クラフト、結果、27 スロット、ホットバー、右はキャラクターパネル（プレイヤー、オフハンド「ВТОРАЯ РУКА」、4 つの防具スロット「БРОНЯ」：ヘルメット、チェストプレート、レギンス、ブーツ）。

- 左クリックで取得・配置・結合・交換、右クリックで半分取得または 1 個配置、左ボタン長押しでドラッグ。
- 右クリック長押しでなぞると通過スロットに 1 個ずつ配置。
- クラフト結果も通常スタック同様にカーソルへ移動可能（空カーソルが必要）。レシピはグリッド内で移動・左右反転可能。
- ユニークアイテム（ツール、ライター、ハサミ、各防具）は 1 個のみ。防具スロットは対応する部位のみ受け付けます。
- インベントリ、オフハンド、グリッド、選択、カーソルは保存。古いレイアウトは移行（旧 `wool_armor` はチェストプレートに）。

基本レシピ（3×3、マークごとに 1 個消費）：

```text
Stone axe (1 axe)      Stone pickaxe (1 pickaxe)    Iron versions
stone stone .          stone stone stone            replace stone with iron
wood  wood  .          .     wood  .                 in the same pattern
.     wood  .          .     wood  .
```

```text
Planks (4)      Campfire (1)          Lighter (1)    Oar (1)          Boat (1)
wood  .  .      stone . stone         stone  .  .    .  planks .      oar    .  .
.     .  .      .     .     .         planks .  .    .  planks .      planks .  planks
.     .  .      planks planks planks  .      .  .    .  .      .      planks planks planks
```

作業台は未実装。ボートのクラフトはオールを消費するため、操舵用にもう 1 本作ります。

石炭鉱石は鉄鉱石に似ており、ツルハシで採掘すると石炭と石が得られます。石炭と板材 1 個でクラフト枠から松明 4 本が作れます。

### ハサミ、羊毛、防具

```text
Iron shears (1, 2 iron ingots):
. . iron
. iron .
. . .
```

ホットバーでハサミを選び、隣接する羊を左クリック：羊毛 1–3 を獲得し、羊は怯えるが死なず、「刈り取り済み」になって毛のないスプライト（ピンクの皮膚、細い体）に変わります。60 ティック（1 分）後に羊毛が生え直し、再び刈れます。タイマーは動物とチャンクキャッシュと共に保存されます。

羊毛防具は 4 点セット（Minecraft 風レシピ）：

| 部位 | コスト | 形 |
| --- | --- | --- |
| ヘルメット | 羊毛 5 | `XXX / X.X` |
| チェストプレート | 羊毛 8 | `X.X / XXX / XXX` |
| レギンス | 羊毛 7 | `XXX / X.X / X.X` |
| ブーツ | 羊毛 4 | `X.X / X.X` |

フルセットで羊毛 24。各部位はユニークで対応スロットのみに入り、インベントリと共に保存されます。

### 焚き火、ボート、移動

- 焚き火は空いた隣接マスに右クリックで設置。ライターで点火し、生肉で調理開始。5 秒後に右クリックで調理肉を回収。プレイヤー近くのアクティブチャンクでのみ調理が進みます。
- 探索で浅い川、湖、海が決定論的に生成。川は徒歩で渡れます。湖・海ではボート外で毎秒体力 5 減少（ポーズ中は停止）。
- ボートは隣接する水面に右クリックで設置、右クリックで乗船、移動キーで操縦、プレイヤーを右クリックで空いた隣接岸へ下船。氷結した水面は溺死を防ぎ歩行を 80% 遅くしますがボートは通常通り動きます。
- ホットバー（またはオフハンド）で選んだ松明はプレイヤーの手で燃えます。焚き火より小さい半径で道を照らし、ごくわずかに暖め（焚き火よりずっと弱く）、敵モブを近づけません。着火ライターを点いた焚き火に使うと消火できます。
- テントは羊毛を三角形に並べてクラフトします（上段 3 個、中央 1 個、下 1 個）。右クリックで隣の空きマスに設置し、左クリックで回収できます。テントを右クリックするとプレイヤーが中に入って眠り、画面が完全に真っ黒になり（黒い画面上に上部の時計とステータスだけが表示され）、時計の針が 8 ゲーム時間ぶん素早く進んで目覚めます（寝られるのは 20:00 以降のみ）。テントに入った時点の体温が保存され、睡眠中もそのまま維持されます。睡眠中は新しいモブが湧かず、既存の動物や敵は C の睡眠ポリシーによって本来いた場所へテレポートされます（C の一括シミュレーションで FPS は落ちません）。敵は朝になると通常どおり消えます。

### モブとナビゲーション

- ゾンビ、スケルトン、スパイダー、ヴァンパイアが夜に出現し、追跡して近接攻撃。ヴァンパイアが最強、ゾンビとスケルトンが最弱。難易度でダメージが変化し、平和難易度では敵が出ません。夜明けや遠距離で消えます。
- スポーンはアクティブチャンク内の完全に見える空き地面で、プレイヤーから 3 マス以上。動物は最大 10 秒に 1 匹（上限 8/12/16）、敵は上限 4/6/8、間隔 8/5/3 秒。
- モブの判断は小さな C11 モジュール（局所回避、全体経路探索なし）、Rust が検証・適用。各モブに方向別 2D スプライト（歩行、攻撃、被弾、死亡）。
- バックグラウンドの Python 3 が共有ナビゲーションモデルを学習（5×5 マップ、Dijkstra ラベル、平均化パーセプトロン）。重みは `$XDG_CACHE_HOME/survive/navigation`（または `~/.cache/survive/navigation`）に排他ロック・原子的置換・学習スクリプトと `mob_learning.py` の SHA-256 でキャッシュされます。Rust が 9×9 の視界を渡し、C が到達可能セルを探索、ランカーが等コスト経路を選びます。モデルが無い・エラー時は従来ポリシーを使用。詳細は `rust_engine/native/NAVIGATION.md`。 もう一つの Python スクリプトが敵モブ向けの火回避モデル（焚き火とプレイヤーの松明の光から離れる）を学習します：`rust_engine/native/train_fire_avoidance.py` が重みを `$XDG_CACHE_HOME/survive/fire_avoidance` にキャッシュし、C ポリシーが学習済みの重みを適用してヒステリシスで選択を滑らかにし、敵モブが光の外へ安定して逃げます。
- 敵モブは火を恐れます。点いた焚き火や松明を持つプレイヤーから逃げ、火に照らされた範囲に入りません。動物も点いた焚き火を避けます。モブの左向きフレームは正しい左右反転なので、どの方向でも逆さまになりません。

### 季節、天気、気温

- **時計**：1 ゲーム日 = 4 分。季節は既定で 30 日（3 か月）。時間帯の長さは季節で滑らかに変化する重み（春は朝、夏は昼、秋は夕、冬は夜）。時刻・暦・年（1 月 1 日に加算）は保存されます。ポーズで停止、インベントリを開いても動物と調理は進みます。
- **紅葉と降水**：木ごとに固定の秋色（黄・橙・赤）。9 月初めはまだ緑で、10 月に向けて黄や赤に変わり、10 月中に徐々に落葉します。4 月には同じように葉が戻り、5 月までに本来の量へ回復します。冬はヴォロネジ型の穏やかな気候（寒く雪の多い冬、雨の多い花咲く春、風の強く乾いた秋）のままですが、夏はサウジアラビア並みの極端な暑さと乾燥になります：6–8 月は雨が一切降らず、灼熱の太陽だけ（+40…+50 °C）。天気はシードと日に依存。
- **樹冠の雪と落ち葉**：降雪時は木や茂みの樹冠にも雪が積もり（気温が零度を上回ると融け、暖かいほど速く、+10 °C 以上では即座に消えます）。落葉は画面ではなくワールド内の木に結び付いています。地面に落ちた葉は 4 日残り、さらに 4 日は枯れて茶色になり、その後消えます。
- **積雪**：雪は降雪時（気温が氷点下のとき）にだけ現れ、少しずつ積もっていきます。降雪がなければ地面に雪はありません（11–4 月の雪の季節に始めたワールドは最初から雪があります）。気温が零度を上回ると融け、暖かいほど速く（雨でも加速）、+10 °C 以上では即座に消えます。5 月には消えます。雪は独立した幾何モデル層（淡い青のタイル、影付きの吹き溜まり、プレイヤー・動物・敵の足跡）で描画され、足跡は時間と共に薄れ融雪で消えます。
- **気温**：冬は 1 月中旬に -20 °C まで急激に下がります（12 月 1 日と 2 月末は -5 °C 前後）。5 月と 9 月は従来どおりの気温（5 月最終日と 9 月 1 日は +22 °C）です。6 月 1 日にはすでに +25 °C で、そこから滑らかに、しかし速やかに 7 月の +45 °C へ上昇し、7 月中旬に +50 °C の頂点に達し、8 月 10 日に +25 °C、9 月 1 日に +22 °C へ戻ります。熱中症は +25 °C から始まります（以前は +35 °C）。0 °C 未満または +25 °C 以上が 15 秒続くと 5 秒ごとに 2 ダメージ。クリエイティブは無効。
- **羊毛防具**：各部位が常に保温（ヘルメット +5 °C、胸 +10 °C、脚 +7 °C、ブーツ +3 °C）。フルセットで +25 °C と快適下限 +5 °C、加熱速度も上昇。気温に関係なく加算されるため、氷点下以外では +25 °C を超えて熱中症になり得ます。外せば体温が下がります。避難所は未実装。
- **パーティクル**：雨は多層の斜め筋（長さ・速度・不透明度が変化）、雪は大きさの異なる層状の結晶で揺れながら降り、近くの結晶には明るい芯。密度はウィンドウ面積と「Частицы」設定に応じて変わり、数回の Cairo パスでまとめて描画。
- **太陽の影**：東から昇り南を通って西へ沈み、夏は高く（7 月 ≈60°）、冬は低い（1 月 ≈30°）。地平線付近で淡くなり、重ならず、夜は消えます。 影は対象のシルエットをそのまま繰り返します。モブはモブの形の影を、木は枝葉と幹の形の影を落とします。
- **夜と焚き火の灯り**：朝と夕方は薄明、夜が最も暗い時間です。焚き火は夜の暗さから「明るさの半径」を切り抜きます。火の周りは昼のように明るく、離れるほど暗さが滑らかに戻ります（半径は以前の光の 2 倍で、色の付いた光斑は描きません）。Vulkan 経路では夜の暗さと焚き火の光の円をフラグメントシェーダーが計算するため、点火しても Cairo の負荷は増えません。

## セーブと永続化

- **バックグラウンド保存**：変更ごとにスナップショットを SQLite へ非同期保存し、保留分は統合されます。「Сохранить и выйти」とウィンドウ終了は最新スナップショットを待ちます。失敗時はポーズして再試行を提示。
- **チャンク保存**：8×8 チャンクを 4×4 サブチャンク 4 行として保存し、変化した行だけをトランザクションで書き込みます。entities、hostiles、mining、fires、boats、drops、water、shoreline、雪の足跡などのフィールドはサブチャンク単位に分割・順序マーカー付き・zlib 圧縮。
- **Rust キャッシュ**：アクティブなエンティティ/採掘/雪の足跡はエンジン内に保持。5×5 窓から外れたチャンクは圧縮キャッシュ（`animals`、`iron_ore`、`tree_colors`、`snow_tracks` を含む）に入り、キャッシュもサブチャンクに分割されるため変更部分だけ書き換わります。
- **移行**：古いセーブは読み込み時に移行（オフハンドと防具スロット、旧 `wool_armor`、雪層と足跡）。旧 `world.json`/`game-state.json` は SQLite に取り込みバックアップとして保持。
- **死亡**：「Возродиться」で初期スポーン付近に全回復で復活。既定では死亡位置にインベントリを落とし、同マスまたは隣接マスから回収（全部入る空きが必要、ユニークツールは複製不可）。「Сохранять инвентарь」でドロップを無効化でき、作成時または「Редактировать」で変更可能。

## レンダリングとパフォーマンス

- **Vulkan 経路**（Linux/BSD の GTK+Cairo かつ Vulkan 利用可能時）：地面、水/岸/氷、スプライトをインスタンス化クアッドとして送信し、オフスクリーン描画後 1 回の Cairo 描画で転送。雨粒・雪片・落ち葉も GPU インスタンスで、夜の暗さと焚き火の光の円は同じシェーダーの uniform です。降雪や点火でフレームコストは変わりません。アトラス UV と静的層をキャッシュし、フレーム用メモリを再利用、雪層は状態/ビューポート単位でキャッシュします。
- **フォールバック**：macOS/Windows や Vulkan 非対応時は Cairo/Glimmer。ゲーム内容は同じです。
- **カリング**：Rust が保守的に可視エンティティ/ドロップのインデックスを返し、GTK/Cairo では不透明スプライトに完全に隠れた物体を第 2 パスで除外（PNG アルファキャッシュ、描画順、アニメーション考慮、プレイヤーは除外しない）。描画リストのみを絞ります。
- **計測**：CPU アクション処理は従来比 ≈5 倍（`bin/bench-cpu`）、GPU フレームは旧 Cairo 経路より ≈2.5 倍高速（`bin/bench-frame`：Vulkan 0.77 ms + 1.00 ms 転送、Cairo 2.48 ms）。
- **統計**：FPS カウンターは常に左上に表示され、単一の FPS 値（実際のレンダリング速度）だけを示します（ゲームロジックは 30 Hz のまま）。
- **更新頻度**：ゲームロジックは 30 Hz で進みますが、ワールド内の描画はフレームコストが許す限り速く再描画されます（左上の FPS カウンターは実際のレンダリング速度なので、最適化がそのまま表れます）。静止・ポーズ画面は連続再描画せず、天気と落ち葉は最大 15 Hz。雪の層と足跡は Numo::NArray がインストールされていればベクトル化されます（`SURVIVE_NO_NUMO=1` で無効）。JIT はワールドを開いた後に遅延有効化（`SURVIVE_JIT=0` で無効）。
- **リソース**：ワールドを出るとテクスチャや Cairo サーフェスを解放し、ゲーム終了時にサウンドプロセスを停止・切り離します。

## 設定とローカライズ

設定画面（`lib/settings_window.rb`）は一般、グラフィック、オーディオ、操作、言語、アクセシビリティの各セクションを持ちます。設定は `lib/settings_manager.rb` が `$XDG_CONFIG_HOME/survive/settings.json`（または各 OS の設定ディレクトリ）に保存し即時適用：全画面、ヒント、フォーカス喪失でポーズ、描画距離、パーティクル（最小/削減/すべて）、滑らかな照明、音量、感度、マウス反転、自動ジャンプ、字幕、高コントラスト、画面揺れ、言語。

- **41 言語**に対応（`locales/*-language.json`）。言語名は常に現地綴りで表示。
- 既定のインターフェース言語はロシア語で、勝手にスペイン語などへ切り替わりません。
- ロケールファイルは現地語のみの翻訳を含みます。不足キーはロシア語辞書（英語は独自の完全辞書）へフォールバックするため、他言語に英語が混入しません。`ruby bin/check-locales` で検証。
- 効果音と環境音は `lib/sound_player.rb` がプラットフォームのオーディオ経由で再生。

## プラットフォーム対応

`lib/platform.rb` が OS 判定、ネイティブライブラリ探索（`.so`/`.dylib`/`.dll`、Homebrew）、設定/データ/キャッシュディレクトリ、実行ファイル検索、オーディオバックエンド、エンジン名を抽象化します。

- **Linux/BSD**：Cairo があれば GTK/Cairo ネイティブ描画、Wayland デスクトップエントリと `Game.png` アイコンを自動登録。
- **macOS/Windows**：Glimmer/LibUI 描画。ランチャー `bin/run` / `bin/run.bat`、ビルド `bin/build-rust-engine` / `.bat`、パッケージ `bin/package-release` / `.bat`。
- アイコンは透明 PNG の絵文字スプライト（GTK は Cairo、他は Glimmer `image`）。

## 開発

```text
lib/          Ruby ゲームコード（セッション、インベントリ、描画、メニュー、設定）
locales/      JSON ローカライズ辞書
assets/       スプライト、アイコン、効果音、地面テクスチャ
rust_engine/  Rust エンジン（ゲームロジック、チャンク、可視性、Vulkan レンダラ）
bin/          ランチャー、ビルド/パッケージ、ベンチマーク、アセット生成
test/         Minitest（Ruby）および Python ナビゲーションテスト
```

**言語の境界**

各言語の役割は一つだけです。ゲームのルールが C 層や Python 層に置かれることはありません。

| 言語 | 役割 | 場所 |
| --- | --- | --- |
| **Ruby** | ゲームの進行と UI：セッション状態、インベントリとアイテム、レシピ、メニュー、設定とローカライズ、保存の制御、入力、HUD 描画（Cairo/Glimmer）、サウンド再生 | `lib/`、`bin/`（Ruby スクリプト） |
| **Rust** | ゲームエンジン：状態とルール（`game/mod.rs`）、ワールド生成（`game/world.rs`）、天候・雪・落ち葉（`game/weather.rs`）、チャンクのパック（`game/storage.rs`）、モブのシミュレーション・スポーン・睡眠の早送り（`game/ai.rs`）、プレイヤーの行動（`game/actions.rs`）、エンジンのテスト（`game/tests.rs`）、Vulkan レンダラー（`renderer.rs`）、可視判定（`visibility.rs`）、Ruby 向け FFI 入口（`lib.rs`） | `rust_engine/src/` |
| **C** | 低レベルなモブ AI のみ：うろつく／逃げる／草を食む判断、Python で学習した重みを使う局所 Dijkstra ナビゲーションと火の回避、およびそのモデルの安定化（光クラス、ヒステリシス）。ゲームルールやレンダリング、シミュレーションループは置きません | `rust_engine/native/mob_ai.c` + `mob_ai.h` |
| **Python** | オフライン学習のみ：ナビゲーションと火の回避の重みを求め、`$XDG_CACHE_HOME/survive/<model>/model.json` にキャッシュします。共有のパーセプトロン、ロック、原子的な置き換え、キャッシュの無効化は `mob_learning.py` にあり、ダイジェストは学習スクリプトとこのモジュールを対象とするため、Python のソースが変わったときだけ学習し直します。キャッシュが有効なら Ruby のワーカーが Python を起動せずに重みを設定します（学習の起動でなく約 0.3 ms） | `rust_engine/native/mob_learning.py`、`train_navigation.py`、`train_fire_avoidance.py` |

`bin/launcher-windows.c` は Windows のネイティブ入口（`SurviveGame.exe` が `bin\run.bat` を起動）で、パッケージ用のインフラでありゲームのロジックではありません。

**ビルドとテスト**

```sh
bash bin/build-rust-engine
PATH="/usr/bin:/bin:$PATH" RUBY=/usr/bin/ruby \
  cargo test --release --manifest-path rust_engine/Cargo.toml

bash bin/check-locales
GEM_PATH="$HOME/.local/share/gem/ruby/3.3.0:$HOME/.local/share/gem/bundle/ruby/3.3.0" \
  /usr/bin/ruby test/shearing_armor_test.rb

/usr/bin/ruby bin/bench-cpu
/usr/bin/ruby bin/bench-frame
python3 test/mob_navigation_test.py
```

各 `test/*_test.rb` は独立した Minitest スイートです。YJIT/RJIT なしの CRuby では JIT ヘルパーがインタプリタにフォールバックし、テストは通過します。

**アセット再生成**

- `ruby bin/build-animation-frames` — プレイヤー、動物、毛を刈った `animal_sheared_*` 羊のフレーム（ImageMagick）。
- `ruby bin/build-leaf-sprites` — 落ち葉（ImageMagick）。
- `ruby bin/build-season-sprites` — 季節の木（ChunkyPNG + ImageMagick）。
- `ruby bin/build-hostile-sprites` — 敵モブのフレーム（ChunkyPNG）。

キャラクター・動物・オブジェクト・アイテムのスプライトはオリジナルの 2D イラストです。地面は Poly Haven の [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) を縮小して使用（[CC0](https://polyhaven.com/license)）。

## 環境変数

| 変数 | 用途 |
| --- | --- |
| `SURVIVE_JIT=0` | 遅延 YJIT/RJIT 有効化を無効にする |
| `SURVIVE_STARTUP_TIMING=1` | Ruby 読み込み・ウィンドウ・初フレームの時刻を表示 |
| `LIBCLANG_PATH` | エンジンビルド時の `libclang` の場所 |
| `RUBY`, `CARGO`, `CC`, `CXX` | スクリプトが使うツールを上書き |
| `BUNDLE_PATH` | Bundler の gem ディレクトリを上書き |
| `RAYON_NUM_THREADS` | Rayon のスレッド数を制限 |
| `WAYLAND_DISPLAY` | Linux で Wayland のウィンドウ/アイコン経路を選択 |
| `GDK_BACKEND` | Wayland セッションでは、分数スケーリング時の描画遅延を避けるためゲームが X11（XWayland）を選択。`GDK_BACKEND=wayland` で上書き |
| `SURVIVE_NO_NUMO` | 雪レイヤーの Numo::NArray 高速化を無効にする（純粋な Ruby 経路に戻る） |
