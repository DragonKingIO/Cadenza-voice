<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/zh-TW-dark.webp">
    <img src="../../cadenza/docs/branding/readme/zh-TW-light.webp" alt="隨言 — 隨口說，隨處寫。" width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <b>繁體中文</b> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">下載 Mac 版</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/zh-cn/">官網（簡中）</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/zh-cn/getting-started/">安裝指南（簡中）</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-zh.mp4">15 秒示範（簡中）</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="回到儲存庫頂端，點選 Star 為隨言加星"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="為隨言加星" height="20" align="middle"></a>
</p>

**隨言會將你說的話轉成文字，插入游標所在位置。** 在筆記、訊息或電子郵件中按一下。按住左側的 <kbd>⌥ Option</kbd> 鍵，說完後放開。使用本機模型就能離線聽寫，無須帳號。

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-zh.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="絨毛錄音聲波"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · 搭載 Apple 晶片且支援 Metal 的 Mac 可用 GPU 執行本機 Qwen3-ASR，並依上下文分辨國語短句中的近音詞。Intel Mac 和單執行緒模式使用 CPU。
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> 第一次聽寫

1. **安裝。** 打開 DMG 檔，將隨言拖到「應用程式」檔案夾，再從該處打開。此預覽版採用臨時簽署（ad hoc），**未經 Apple 公證**。如果 macOS 阻擋隨言，請先確認下載的檔案來自官方發布頁面，再選取<strong>「系統設定」→「隱私權與安全性」→「強制打開」</strong>。
2. **授予權限。** 「麥克風」用來收音。「輔助使用」讓隨言能插入文字。「輸入監控」用來偵測快速鍵。只有 Apple 內建的辨識引擎需要「語音辨識」權限。「螢幕錄製」權限可自行選擇是否授予，用於擷取螢幕畫面。
3. **選擇模型。** 從選單列打開設定，下載支援你所用語言的本機模型。在「備忘錄」中試試聽寫。按下 <kbd>Esc</kbd> 即可取消。若無法插入文字，可從選單列拷貝上一次的辨識結果。

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> 隨言有哪些功能？

- **整理聽寫內容。** 在本機移除贅詞和重複的內容。你也可以將人名和專業術語加入個人詞彙表。
- **邊說邊翻譯。** 另外設定一組快速鍵來插入譯文。你可以使用 Ollama 在本機執行相容的 AI 模型。
- **從圖片拷貝文字。** 選取螢幕上的一個區域，擷取文字或讀取 QR Code。Apple Vision 會在你的 Mac 上處理影像。
- **變更錄音方式。** 可改成按一下開始錄音，再按一下停止，也可以配對小米藍牙語音遙控器 2 或 2 Pro。

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> 選擇本機模型

| 模型 | 下載大小 | 適用情境 |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | 國語、粵語、英語、日語和韓語 |
| Paraformer | 244 MB | 國語夾雜英文單字，不含標點符號 |
| Parakeet TDT v3 | 488 MB | 25 種歐洲語言 |
| FireRedASR2 | 521 MB | 國語和英語，不含標點符號 |
| Qwen3-ASR 0.6B | 879 MB | 多語言聽寫，含標點符號，記憶體用量較高 |

下載大小為概略值。如果 SenseVoice 支援你所用的語言，建議先試用。其餘四款模型仍在實驗階段。你可以親自朗讀相同的句子，比較各模型的辨識結果。變更介面語言不會改變辨識語言。

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> 哪些資料會傳出你的 Mac？

使用本機辨識時，音訊會留在你的 Mac 上。隨言不會收集使用情況分析資料，也不會儲存錄音。使用雲端辨識時，必須個別授權每家服務供應商，隨言也可能傳送詞彙提示。即使取消辨識，也無法收回已傳送的音訊。若啟用雲端潤飾或翻譯功能，即使使用本機辨識，隨言仍會將辨識出的文字傳送至你選擇的服務。憑證會保存在 macOS 鑰匙圈中。

**早期預覽版。** 部分 App 不支援直接插入文字。隨言不會在密碼欄位中插入文字。除了英文和簡體中文之外，其餘八種語言的譯文皆由機器產生，尚待母語使用者審閱。

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> 本機 API

開發者 API 預設關閉，啟用後只在這台 Mac 上監聽。 [本機 API](../../cadenza/docs/LOCAL-API.md) · [硬體整合](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>從原始碼建置</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [從原始碼建置 (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[參與貢獻](../../CONTRIBUTING.md) · [私下回報安全問題](../../SECURITY.md)

[MIT](../../LICENSE) · [隱私權說明](../../cadenza/PRIVACY.zh-CN.md) · [使用條款](../../cadenza/TERMS.zh-CN.md) · [第三方聲明](../../cadenza/THIRD_PARTY_NOTICES.zh-CN.md)
