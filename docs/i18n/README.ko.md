<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/ko-dark.webp">
    <img src="../../cadenza/docs/branding/readme/ko-light.webp" alt="Cadenza — 입력하는 곳에서 말하세요." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <b>한국어</b><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Mac용 다운로드</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">웹사이트(영어)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">설치 안내(영어)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">15초 시연(영어)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="저장소 상단으로 돌아가 Star를 클릭하세요"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="GitHub에서 Cadenza에 별표 추가" height="20" align="middle"></a>
</p>

**Cadenza는 말한 내용을 텍스트로 변환해 커서 위치에 입력합니다.** 메모나 메시지, 이메일에서 텍스트를 입력할 곳을 클릭하세요. 왼쪽 <kbd>⌥ Option</kbd> 키를 누른 채로 말한 다음 키를 놓으세요. 로컬 모델을 사용하면 계정 없이 오프라인에서도 받아쓰기를 할 수 있습니다.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="보송한 녹음 파형"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · 지원되는 Apple Silicon Mac에서 Qwen3-ASR은 Metal로 오프라인 받아쓰기를 처리하고 짧은 표준 중국어 문장에서 문맥에 따라 발음이 비슷한 단어를 구별할 수 있습니다. Intel Mac과 단일 스레드 모드에서는 CPU를 사용합니다.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> 처음 받아쓰기

1. **설치하기.** DMG 파일을 열고 앱을 응용 프로그램 폴더로 드래그한 다음 해당 폴더에서 실행하세요. 이 미리보기 버전에는 임시 서명(ad hoc)이 적용되어 있으며 **Apple의 공증을 받지 않았습니다**. macOS에서 실행을 차단하면 공식 릴리스에서 다운로드한 파일인지 확인한 후 **시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기**를 선택하세요.
2. **권한 허용하기.** 마이크 권한은 음성을 입력받는 데 필요합니다. 손쉬운 사용 권한은 텍스트를 삽입하는 데, 입력 모니터링 권한은 단축키를 감지하는 데 필요합니다. 음성 인식 권한은 Apple 내장 엔진을 사용할 때만 필요합니다. 스크린샷을 위한 화면 기록 권한은 선택 사항입니다.
3. **모델 선택하기.** 메뉴 막대에서 설정을 열고 사용하는 언어를 지원하는 로컬 모델을 다운로드하세요. 메모 앱에서 받아쓰기를 해 보세요. 취소하려면 <kbd>Esc</kbd> 키를 누르세요. 텍스트가 삽입되지 않으면 메뉴 막대에서 마지막 결과를 복사하세요.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> 주요 기능

- **받아쓴 내용 다듬기.** 로컬에서 불필요한 추임새와 반복 표현을 제거합니다. 개인 어휘 목록에 이름과 전문 용어를 추가할 수 있습니다.
- **말하면서 번역하기.** 번역된 텍스트를 삽입하는 단축키를 별도로 지정하세요. Ollama를 사용하면 호환되는 AI 모델을 로컬에서 실행할 수 있습니다.
- **이미지에서 텍스트 복사하기.** 화면의 일부를 선택해 텍스트를 추출하거나 QR 코드를 읽을 수 있습니다. Apple Vision은 Mac에서 실행됩니다.
- **녹음 방식 변경하기.** 키를 한 번 눌러 녹음을 시작하고 다시 눌러 중지하는 방식으로 전환하거나 Xiaomi Bluetooth Voice Remote 2 또는 2 Pro를 페어링할 수 있습니다.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> 로컬 모델 선택하기

| 모델 | 다운로드 크기 | 적합한 용도 |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | 표준 중국어, 광둥어, 영어, 일본어, 한국어 |
| Paraformer | 244 MB | 영어 단어가 섞인 표준 중국어, 문장 부호 미지원 |
| Parakeet TDT v3 | 488 MB | 유럽 25개 언어 |
| FireRedASR2 | 521 MB | 표준 중국어와 영어, 문장 부호 미지원 |
| Qwen3-ASR 0.6B | 879 MB | 문장 부호를 지원하는 다국어 받아쓰기, 메모리 사용량이 더 많음 |

다운로드 크기는 대략적인 수치입니다. 사용하는 언어를 SenseVoice가 지원한다면 이 모델부터 사용해 보세요. 나머지 네 모델은 실험 단계입니다. 같은 문장을 직접 소리 내어 읽고 모델별 결과를 비교해 보세요. 인터페이스 언어를 변경해도 음성 인식 언어는 바뀌지 않습니다.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Mac 외부로 전송되는 정보는 무엇인가요?

로컬 음성 인식을 사용하면 오디오가 Mac 외부로 전송되지 않습니다. Cadenza는 사용 분석 데이터를 수집하지 않으며 녹음 파일을 저장하지 않습니다. 클라우드 음성 인식은 서비스 제공업체별로 권한을 허용해야 하며, 어휘 힌트도 함께 전송될 수 있습니다. 받아쓰기를 취소해도 이미 전송된 오디오는 회수할 수 없습니다. 선택 사항인 클라우드 문장 다듬기 및 번역 기능을 사용하면 로컬 음성 인식을 사용할 때도 인식된 텍스트가 선택한 서비스로 전송됩니다. 인증 정보는 macOS 키체인에 보관됩니다.

**초기 미리보기 버전입니다.** 일부 앱에서는 텍스트 직접 삽입을 지원하지 않습니다. 암호 입력란은 삽입 대상에서 제외됩니다. 영어와 중국어 간체를 제외한 8개 언어의 번역은 기계 번역으로 작성되었으며 원어민 검토를 기다리고 있습니다.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> 로컬 API

개발자 API는 기본적으로 꺼져 있으며 켜도 이 Mac에서만 연결을 받습니다. [로컬 API](../../cadenza/docs/LOCAL-API.md) · [하드웨어](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>소스에서 빌드</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [소스에서 빌드 (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[기여하기](../../CONTRIBUTING.md) · [보안 문제 비공개 신고](../../SECURITY.md)

[MIT](../../LICENSE) · [개인정보 처리방침](../../cadenza/PRIVACY.md) · [이용 약관](../../cadenza/TERMS.md) · [타사 고지](../../cadenza/THIRD_PARTY_NOTICES.md)
