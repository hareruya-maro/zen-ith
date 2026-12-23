<p align="center">
  <img src="design/app-icon/Zen-ith-1024.png" width="128" height="128" alt="Zen-ith Icon" />
</p>

<h1 align="center">Zen-ith</h1>

<p align="center">
  <strong>開発者のための macOS スマートキャッシュ＆ダウンロードクリーナー</strong><br />
  Xcode / Simulator / Android / Node.js / Python・AI / Docker / ワークスペース / ダウンロードフォルダを一括可視化・安全整理
</p>

---

## ✨ 特徴 (Features)

### 1. メインウィンドウとメニューバー
- 起動するとサイズ変更可能なメインウィンドウが開きます。メニューバーのアイコンをクリックすると、その直下でもスキャン結果の確認・検索・クリーンアップができます。
- メインウインドウを閉じるとDockのアイコンが消え、メニューバーに常駐します。メインウインドウを開き直すとDockにも再表示されます。
- メニュー直下の右上にある「メインウインドウを開く」ボタンで、同じ結果を広い画面に表示できます。検索条件と選択項目は両方の画面で共有されます。
- スクロール中は、表示中のカテゴリの見出しが一覧上部に固定されます。見出しの矢印やカテゴリ名をクリックすると、その場で折りたためます。
- 一括選択の右にある「並び替え」（↑↓）で、カテゴリ内の項目をサイズ（初期値は大きい順）、ディレクトリパス、最終更新日（新しい順）、ディレクトリ名の順に切り替えられます。カテゴリ自体は合計サイズの大きい順です。
- Dockerのリソースには実際のディレクトリパスや最終更新日がないため、パス順・最終更新日順を選んでもサイズの大きい順に表示します。ディレクトリ名順ではリソースの表示名を使います。
- カテゴリを展開すると、各ファイルのフルパスが項目名の下に表示されます。長いパスはウィンドウ幅に合わせて折り返し、テキストを選択してコピーできます。
- **メニューバーアイコン＆バッジ表示**: アプリアイコンの「3層のキャッシュスラブ」を単色化した専用テンプレートアイコンを表示します。背景は透明で、メニューバーの明暗に合わせて自動で白黒が切り替わります。設定した容量アラート閾値を超過したときは赤い警告バッジ、スキャン中は小さな進行中バッジを表示します（設定から検出容量テキストの併記も可能）。
- 現在の **Mac 空き容量 / 総容量** と、選択した項目を削除した後の **回復予測容量（`削除後: XX.X GB (+XX.X GB)`）** をリアルタイムゲージで表示します。

### 2. ダウンロードフォルダのインテリジェント整理 (`~/Downloads`, `~/Desktop`)
単なる「古いファイル削除」ではなく、システム状態を照合して本当に不要なファイルだけを特定します：
- **✅ インストール済インストーラー検出**: `.dmg` / `.pkg` のファイル名を `/Applications` および `~/Applications` のインストール済み `.app` と照合。削除時はマウント中の仮想ディスクも `/usr/bin/hdiutil detach` で自動アンマウントします。
- **📂 解凍済アーカイブ検出**: `.zip` / `.tar.gz` / `.tgz` と同名の展開済みフォルダが同一ディレクトリに存在するかを判定。
- **👯 3段階完全一致重複検出**: 命名パターン（`file (1).pdf`, `file copy.zip` 等）→ バイトサイズ完全一致 → **CryptoKit (`SHA256`) ハッシュ完全一致** の3段階検証で誤爆ゼロの重複検出を実現。

### 3. ワークスペース深層スキャン ＆ Docker CLI 連携
- **ワークスペース深層スキャン**: 登録した開発フォルダ（`~/dev`, `~/Projects` 等）配下の `node_modules`、`Pods`、`.venv` / `venv`、`.next`、`.nuxt`、`.turbo`、`target`、`build`、`.gradle`、`.terraform` などを高速列挙（`skipDescendants` によるネストスキップ最適化済）。`.git/index` や `package.json` の更新日時から「最終アクティブ日（N日前）」を算出します。
- **Docker 連携**: `docker system df` と連携し、未使用 Images・停止中 Containers・BuildKit Cache を安全に `docker prune`。データベース消失リスクのある `Local Volumes` は自動選択から保護し、`Docker.raw` 等の仮想ディスク肥大化も可視化します。

### 4. ✨ AI解説・質問アドバイザー（「これ消して大丈夫？」を即座に解決）
- 各行の **「✨ AI解説」** ボタンを押すと、0ms で「これは何か」「消すとどうなるか」「再生成コマンド」「実フォルダ内の内訳」をインライン表示。
- さらにフリーテキストやワンクリック質問チップから、ローカル CLI（**Antigravity CLI (`agy`)** / **Claude Code (`claude`)** / **ChatGPT・Codex CLI (`codex`)**）、ローカル LLM（**`Ollama`**）、または **`Gemini API`** / **`ChatGPT (OpenAI API)`** に直接質問できます。

### 5. 柔軟なフィルタ・検索・安全設計・スキップ診断
- **スマートフィルタ**: `✨ 推奨` / `すべて` / `30日以上` / `90日以上` のワンクリック切り替え。
- **インクリメンタル検索**: プロジェクト名・パス・Simulator の OS バージョン（例: `iOS 18.2`, `Android 14`, `node_modules`）で即座に絞り込み。
- **一括選択 ＆ 行ごとの単一削除**: 全タイプ一括 ON/OFF チェックボックス、カテゴリ（タイプ）単位の一括チェックボックス、個別チェックボックスによる柔軟な選択に加え、各行のゴミ箱ボタンから1項目だけを即座に削除可能。
- **ハイブリッド削除モード**: ダウンロードファイルや `Xcode Archives` は「ゴミ箱」へ移動し、再生成可能な純粋キャッシュは高速に直接削除（すべてゴミ箱へ移動するセーフティモードも選択可）。
- **⚠️ 要確認バッジ保護**: `Xcode Archives`、Simulator 仮想端末、ローカル LLM モデル（Ollama / Hugging Face / LM Studio）、`Docker Local Volumes` などの重要データは自動一括選択から除外し、誤削除を防止します。
- **⛔ スキップ原因の自動診断 ＆ ワンクリック解決**:
  - 読み取り専用キャッシュ（`chmod -R u+w`）や Simulator 端末（`xcrun simctl delete`）は削除時に自動リカバリを実行。
  - `root` 権限で保護されたシステムキャッシュ（`CoreSimulator/Caches/dyld` 等）やプロセス使用中などでスキップされた項目は、**スキップされた具体的な理由と対処手順**をインライン表示し、**「🔒 管理者権限で削除 (Touch ID / パスワード)」**・**「コマンドをコピー」**・**「フルディスクアクセス設定を開く」** からその場で解決できます。

### 6. 自動化 ＆ Sparkle 2 オートアップデート
- バックグラウンド定期スキャン（1時間ごと / 6時間ごと / 毎日 / 手動）と、**スライダーで最大 500 GB まで自由に調整可能な容量アラート**（通知センター通知 ＆ メニューバー警告バッジ連動）。
- `SMAppService` による Mac ログイン時の自動起動。
- **Sparkle 2** による GitHub Releases からの自動アップデート対応。

---

## CodexなどのAIエージェントから使う（MCP）

1. Zen-ithを起動し、設定の「MCPでスキャン結果を共有」をオンにします。メニューバーに常駐している間も使えます。複数起動時は先に起動したアプリが接続先になります。
2. Codexの場合は `~/.codex/config.toml` に以下を追加し、接続し直します。インストール先が異なる場合は実行ファイルのパスを変更してください。他のMCPクライアントでも同じコマンドと引数をstdioサーバーとして登録できます。

   ```toml
   [mcp_servers.zen_ith]
   command = "/Applications/Zen-ith.app/Contents/MacOS/Zen-ith"
   args = ["--mcp"]
   ```

3. 例えば「Zen-ithのスキャン結果から容量の大きい候補を10件、パスと注意点付きで見せて。まだ削除しないで」と依頼します。
4. 移動も任せる場合だけ「MCPからゴミ箱への移動を許可」をオンにし、対象を指定してください。共有をオフにすると移動許可も解除されます。

**共有と移動は初期状態ではオフです。** 共有すると、同じMacユーザーで動作する他のプログラムもローカルソケット経由で全件のパスなどを取得できます。接続したAIサービスにも情報が渡る場合があります。移動許可中はエージェントが確認フラグを指定すると、アプリ側の確認ダイアログなしで移動します。

| ツール | 動作 |
| --- | --- |
| `list_scan_items` | 起動中のアプリの直近のスキャン結果を検索条件に関係なく容量順に50件ずつ返します。続きは前の応答の `nextOffset` を `offset` に指定し、同じ `scanID` を渡します。再スキャンは行いません。 |
| `trash_scan_items` | 一覧の `scanID`、対象の `id` を列挙した `ids`（1〜50件）、`confirm: true` が必要です。成功分は一覧から除き、`moved` と `failed` で結果を返します。 |

スキャン・削除中は完了を待ってください。再スキャンや削除で一覧が更新されると以前の `scanID` は無効になります。引数なしで先頭から取得し直してください。要注意項目やDockerのprune操作は対象外です。移動直前にファイルの識別情報と更新時刻を照合します。ディレクトリは中身ごと移動され、配下の全ファイルの変更までは検出できません。通常の削除設定にかかわらず、MCPからは完全削除や管理者権限での再試行は行いません。

## 📂 スキャン対象カテゴリ一覧

| カテゴリ | 主な検出対象パス・リソース |
| :--- | :--- |
| **ダウンロード整理** | `~/Downloads`, `~/Desktop` 内のインストール済 `.dmg`/`.pkg`、解凍済 `.zip`/`.tar.gz`、SHA-256 完全重複ファイル、長期放置アーカイブ |
| **ワークスペース** | 各プロジェクト配下の `node_modules`, `Pods`, `ios/Pods`, `.venv`, `venv`, `.next`, `.nuxt`, `.turbo`, `.parcel-cache`, `.astro`, `vendor/bundle`, `.terraform`, `target`, `build`, `.gradle`, `.cxx` |
| **Docker / コンテナ** | Unused Images, Stopped Containers, Build Cache, Local Volumes (⚠️保護), `Docker.raw` / `~/.orbstack` / `~/.colima` 仮想ディスクサイズ |
| **Xcode / iOS** | `DerivedData`, `Archives` (⚠️保護), `iOS / watchOS / tvOS / visionOS DeviceSupport`, `CoreSimulator/Caches` (OSバージョン別展開), `CoreSimulator/Devices` (端末名＋OS表示・⚠️保護), `SwiftPM (repositories / artifacts / manifests)`, `CocoaPods` |
| **Android / Flutter** | `Android AVD` (API/OS表示・⚠️保護), `Android SDK system-images` (API/OS表示), `Gradle caches / wrapper / daemon`, `Flutter / Dart ~/.pub-cache` |
| **Node.js / Web** | `npm (_cacache)`, `Yarn`, `pnpm store`, `Bun cache`, `Metro / React Native Temp`, `.expo`, `Playwright (ms-playwright)`, `Cypress`, `Puppeteer`, `Turborepo`, `Vercel CLI` |
| **Python / AI** | `pip`, `Poetry`, `uv`, `Hugging Face (hub / datasets)` (⚠️保護), `PyTorch` (⚠️保護), `Ollama Models` (⚠️保護), `LM Studio Models` (⚠️保護), `OpenAI Whisper` (⚠️保護) |
| **クラウド / IDE** | `gcloud logs`, `AWS CLI / SAM`, `Terraform plugin-cache`, `Cargo (registry / git)`, `Go module cache`, `Homebrew`, `JetBrains (IntelliJ / WebStorm / PyCharm 等)`, `Android Studio (Google)`, `VS Code`, `Cursor`, `Zed` |

---

## 🚀 インストール方法

### GitHub Releases からインストール
1. [Releases ページ](https://github.com/hareruya-maro/zen-ith/releases) から最新の `Zen-ith-Installer.dmg`（または `Zen-ith-macOS.zip`）をダウンロードします。
2. `Zen-ith.app` を `/Applications` フォルダへドラッグ＆ドロップして起動します。

---

## 🛠️ 開発・ビルド方法

### 動作要件
- **macOS**: 14.0 (Sonoma) 以降
- **Xcode**: 16.0 以降（Swift 6.0）

### デバッグビルド＆起動
```zsh
# ビルドのみ
./scripts/build_app.sh

# ビルドしてそのまま起動
./scripts/build_app.sh --run
```

### 単体テストの実行
```zsh
xcodebuild -project Zen-ith.xcodeproj \
  -scheme Zen-ith \
  -destination 'platform=macOS' \
  -derivedDataPath .build/DerivedData \
  build-for-testing && \
  /Applications/Xcode.app/Contents/Developer/usr/bin/xctest \
  .build/DerivedData/Build/Products/Debug/Zen-ith.app/Contents/PlugIns/Zen-ithTests.xctest
```

### 配布用パッケージ（`.app` / `.zip` / `.dmg` / `appcast.xml`）の生成
```zsh
./scripts/package_release.sh
```
Developer ID 署名・Apple 公証（Notarization）・Sparkle 2 自動更新フィードの詳しい運用手順は **[`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md)** を参照してください。
