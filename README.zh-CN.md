<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="cadenza/docs/branding/readme/zh-CN-dark.webp">
    <img src="cadenza/docs/branding/readme/zh-CN-light.webp" alt="随言 — 随口说，随处写。" width="100%">
  </picture>
</p>

<p align="center">
  <a href="README.md" title="English">English</a> · <b>简体中文</b> · <a href="docs/i18n/README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="docs/i18n/README.ja.md" title="日本語">日本語</a> · <a href="docs/i18n/README.ko.md" title="한국어">한국어</a><br>
  <a href="docs/i18n/README.de.md" title="Deutsch">Deutsch</a> · <a href="docs/i18n/README.es.md" title="Español">Español</a> · <a href="docs/i18n/README.fr.md" title="Français">Français</a> · <a href="docs/i18n/README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="docs/i18n/README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">下载 Mac 版</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/zh-cn/">官网</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/zh-cn/getting-started/">安装指南</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-zh.mp4">15 秒演示</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="回到仓库顶部，点击 Star 给随言加星"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="给随言点个 Star" height="20" align="middle"></a>
</p>

**随言是 Mac 上的开源语音输入工具。** 在聊天框、备忘录或邮件里点一下，按住左侧 <kbd>⌥ Option</kbd> 说话，松开后，文字就写到光标处。下载好本地模型，断网也能用，无需注册。

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-zh.mp4"><img src="cadenza/docs/branding/readme/recording.png" width="180" alt="毛绒录音声波"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · 支持 Metal 的 Apple 芯片 Mac 可用 GPU 运行本地 Qwen3-ASR，并结合上下文区分普通话短句里的近音词。Intel Mac 和单线程模式使用 CPU。
</p>

## <img src="cadenza/docs/branding/readme/keys.webp" width="32" alt=""> 第一次听写

1. **安装应用。** 打开 DMG，把随言拖进“应用程序”，再从那里启动。预览版使用临时签名，**尚未经过 Apple 公证**。如果 macOS 拦截，请先核对下载来源和发布页提供的校验和，再到“系统设置 → 隐私与安全性”中点“仍要打开”。
2. **允许必要权限。** 麦克风用于录音，辅助功能用于写入文字，输入监控用于识别全局快捷键。只有选用 Apple 自带识别才需要语音识别权限，截图时才需要屏幕录制权限。
3. **下载模型，试说一句。** 从菜单栏打开“设置 → 语音识别 → 本地模型”，下载支持你所说语言的模型。打开备忘录试试。录音时按 <kbd>Esc</kbd> 可取消，写入失败时可从菜单栏复制上次结果。

## <img src="cadenza/docs/branding/readme/pen.webp" width="32" alt=""> 日常怎么用

- **整理口语。** “嗯，我们我们下午三点见”可以在本机整理成“我们下午三点见”。常写错的人名、产品名和术语，可以加进词库。
- **说话时翻译。** 给翻译单独设一个快捷键，松开就能写入译文。也可以通过 Ollama 在本机运行兼容的 AI 模型。
- **提取截图文字。** 框选屏幕区域，复制文字或读取二维码。默认由本机的 Apple Vision 识别。
- **换一种录音方式。** 可改为点一下开始、再点一下结束，也可以配对小米蓝牙语音遥控器 2 或 2 Pro。点菜单栏图标就能切换麦克风和识别引擎。

## <img src="cadenza/docs/branding/readme/layers.webp" width="32" alt=""> 本地模型怎么选

| 模型 | 下载量 | 适用场景 |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | 普通话、粤语、英语、日语和韩语 |
| Paraformer | 244 MB | 中文里常夹英文，不输出标点 |
| Parakeet TDT v3 | 488 MB | 25 种欧洲语言 |
| FireRedASR2 | 521 MB | 普通话和英语，不输出标点 |
| Qwen3-ASR 0.6B | 879 MB | 多语种听写，带标点，内存占用较高 |

下载量为近似值。日常听写可以先试 SenseVoice，另外四款仍处于实验阶段。用[自己的声音比较模型](https://dragonkingio.github.io/cadenza-site/zh-cn/compare-models/)，就能看到同一段录音的错误率和识别耗时。**界面语言和识别语言分开设置。**

## <img src="cadenza/docs/branding/readme/lock.webp" width="32" alt=""> 哪些内容会离开 Mac？

- **本地识别**让录音留在 Mac 上。随言不收集使用统计，不保存录音。上次识别结果只保留在内存里，服务凭据放在系统钥匙串中。
- **云端识别**需要你逐家授权。服务商会收到音频，也可能收到词库提示。取消录音无法撤回已经发送的音频。云端不可用时，可以让支持当前语种的本地模型接手。
- **云端润色和翻译**会把识别后的文字发送给所选服务，即使听写用的是本地模型。这两项功能都可选。详见[隐私说明](cadenza/PRIVACY.zh-CN.md)。

**目前为早期预览版。** 部分应用不支持直接写入，密码框不会写入。应用界面和本页各有十种语言。除简体中文和英文外，其余八种译文由机器生成，尚未经过母语使用者审校。

[本地模型说明](cadenza/docs/LOCAL-MODELS.md) · [准确度基准](cadenza/docs/ACCURACY.md) · [截图工具](cadenza/docs/SCREENSHOT.md) · [更新记录](https://dragonkingio.github.io/cadenza-site/zh-cn/changelog/)

## <img src="cadenza/docs/branding/readme/code.webp" width="32" alt=""> 开发与贡献

[本地接口](cadenza/docs/LOCAL-API.md)默认关闭，启用后只监听 `127.0.0.1`。Mac 上的程序可以提交音频、取回文字。接入[硬件设备](cadenza/docs/HARDWARE-INTEGRATION.md)时，可以为每个设备分配单独的令牌，随时撤销。

<details>
<summary><b>从源码构建</b></summary>

先用 `xcode-select --install` 安装 Xcode 命令行工具。以下命令只生成通用安装包，不会替换已安装的应用。

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

生成文件为 `cadenza/build/stage.noindex/Cadenza.app.zip`。隔离预览和自测方法见[开发指南](cadenza/docs/DEVELOPING.md)（英文）。

</details>

<details>
<summary><b>兼容性与测试范围</b></summary>

[自动化测试](.github/workflows/ci.yml)覆盖 macOS 15 和 26 上的 Apple 芯片与 Intel 机型。最低支持 macOS 14，当前自动化测试未覆盖该版本。日常使用验证来自运行 macOS 26 的 Apple 芯片 Mac，Intel 和较早系统仍缺少人工实机验证。

云端识别中，讯飞和 Deepgram 用合成语音做过联网测试，其余服务商使用模拟网络响应测试。列出服务商名称仅为说明集成范围，不代表关联或背书。详见[平台支持说明](cadenza/docs/PLATFORMS.md)（英文）。

</details>

[参与贡献](CONTRIBUTING.md) · [行为准则](CODE_OF_CONDUCT.md) · [私下报告安全问题](SECURITY.md)

[MIT](LICENSE) · [隐私说明](cadenza/PRIVACY.zh-CN.md) · [使用条款](cadenza/TERMS.zh-CN.md) · [第三方声明](cadenza/THIRD_PARTY_NOTICES.zh-CN.md)
