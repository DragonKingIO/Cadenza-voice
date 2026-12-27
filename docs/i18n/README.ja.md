<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/ja-dark.webp">
    <img src="../../cadenza/docs/branding/readme/ja-light.webp" alt="Cadenza — 入力する場所で、話すだけ。" width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <b>日本語</b> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Mac 版をダウンロード</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">公式サイト（英語）</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">導入ガイド（英語）</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">15 秒の動画（英語）</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="リポジトリの上部に戻り、Star をクリックしてください"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="GitHub で Cadenza にスターを付ける" height="20" align="middle"></a>
</p>

**Cadenzaは、話した内容をカーソルの位置にテキストとして入力します。** メモやメッセージ、メールの入力欄をクリックします。左の <kbd>⌥ Option</kbd> キーを押したまま話し、話し終えたらキーを放します。ローカルモデルを使えば、アカウントなしでオフラインでも音声入力できます。

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="録音中のふわふわの波形"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · 対応する Apple シリコン搭載 Mac では、Qwen3-ASR が Metal を使ってオフラインで音声を認識し、短い中国語（標準語）の発話で発音の似た単語を文脈から判別できます。Intel Mac とシングルスレッドモードでは CPU を使用します。
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> 音声入力を試す

1. **インストールする。** DMGファイルを開き、アプリを「アプリケーション」フォルダにドラッグして、そこから起動します。このプレビュー版にはアドホック署名が施されていますが、**Appleの公証を受けていません**。macOSが起動をブロックした場合は、公式リリースからダウンロードしたことを確認してから、<strong>「システム設定」→「プライバシーとセキュリティ」→「このまま開く」</strong>を選択してください。
2. **アクセスを許可する。** 「マイク」は音声の取り込みに、「アクセシビリティ」はテキストの挿入に、「入力監視」はショートカットの検出に使います。「音声認識」の許可が必要なのは、Appleの内蔵音声認識エンジンを使う場合だけです。「画面収録」の許可は任意で、スクリーンショットの撮影に使います。
3. **モデルを選ぶ。** メニューバーから設定を開き、使いたい言語に対応したローカルモデルをダウンロードします。「メモ」アプリで試してみましょう。キャンセルするには <kbd>Esc</kbd> キーを押します。テキストを挿入できない場合は、メニューバーから直前の認識結果をコピーできます。

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> できること

- **音声入力した文章を整える。** 「えーと」などのつなぎ言葉や繰り返しをMac上で取り除きます。人名や専門用語を単語リストに追加できます。
- **話しながら翻訳する。** 翻訳したテキストを挿入するためのショートカットを別に設定できます。Ollama を使えば、対応するAIモデルをMac上で実行できます。
- **画像からテキストをコピーする。** 画面上の範囲を選択して、テキストを抽出したり、QRコードを読み取ったりできます。AppleのVisionがMac上で処理します。
- **録音方法を変える。** キーを1回押すと録音を開始し、もう1回押すと停止する方式に切り替えられます。Xiaomi Bluetooth Voice Remote 2または2 Proをペアリングすることもできます。

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> ローカルモデルを選ぶ

| モデル | ダウンロードサイズ | 適した用途 |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | 中国語（標準語）、広東語、英語、日本語、韓国語 |
| Paraformer | 244 MB | 英単語が混じる中国語（標準語）。句読点なし |
| Parakeet TDT v3 | 488 MB | ヨーロッパの25言語 |
| FireRedASR2 | 521 MB | 中国語（標準語）と英語。句読点なし |
| Qwen3-ASR 0.6B | 879 MB | 句読点付きの多言語音声入力。メモリ使用量は多め |

サイズは目安です。使いたい言語にSenseVoiceが対応していれば、まずはSenseVoiceを試してみてください。ほかの4つは実験段階です。自分の声で同じ文章を読み上げて、各モデルの認識結果を比べてみましょう。画面の表示言語を変更しても、音声認識の言語は変わりません。

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Macの外部に送信されるデータは？

ローカルで音声認識を行う場合、音声はMacの外部に送信されません。Cadenzaには利用状況の分析機能がなく、録音データも保存しません。クラウドで音声認識を行うには、サービス提供元ごとに許可が必要です。音声とともに、認識の手がかりとなる単語情報も送信される場合があります。キャンセルしても、送信済みの音声は取り消せません。オプションのクラウドによる文章の推敲や翻訳を使うと、音声認識をローカルで行っていても、認識したテキストが選択したサービスに送信されます。認証情報はmacOSのキーチェーンに保管されます。

**初期プレビュー版です。** 一部のアプリではテキストを直接挿入できません。パスワード入力欄は対象外です。英語と簡体字中国語を除く8言語の翻訳は機械翻訳で、各言語のネイティブスピーカーによる確認はまだ済んでいません。

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> ローカル API

開発者向け API は初期状態で無効です。有効にしても、この Mac 上でのみ接続を受け付けます。 [ローカル API](../../cadenza/docs/LOCAL-API.md) · [ハードウェア](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>ソースからビルド</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [ソースからビルド (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[開発に参加](../../CONTRIBUTING.md) · [セキュリティの問題を非公開で報告](../../SECURITY.md)

[MIT](../../LICENSE) · [プライバシー](../../cadenza/PRIVACY.md) · [利用規約](../../cadenza/TERMS.md) · [第三者のライセンス](../../cadenza/THIRD_PARTY_NOTICES.md)
