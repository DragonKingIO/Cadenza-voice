<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/ru-dark.webp">
    <img src="../../cadenza/docs/branding/readme/ru-light.webp" alt="Cadenza — Говорите там, где печатаете." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <b>Русский</b>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Скачать для Mac</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Сайт (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Руководство (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">Демо на 15 секунд (EN)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Перейдите к началу страницы репозитория и нажмите Star"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Поставить звезду Cadenza на GitHub" height="20" align="middle"></a>
</p>

**Cadenza преобразует речь в текст и вставляет его в позицию курсора.** Щёлкните в заметке, сообщении или письме. Удерживайте левую клавишу <kbd>⌥ Option</kbd>, продиктуйте текст и отпустите клавишу. С локальной моделью можно диктовать без подключения к интернету и без учётной записи.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="Плюшевая волна во время записи"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · На совместимых Mac с чипом Apple Qwen3-ASR может использовать Metal для диктовки без интернета и различать по контексту близкие по звучанию слова в коротких фразах на стандартном китайском языке. На Mac с процессором Intel и в однопоточном режиме используется ЦП.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Первая диктовка

1. **Установите приложение.** Откройте файл DMG, перетащите приложение в папку «Программы» и запустите его оттуда. Эта предварительная версия подписана методом ad hoc и **не заверена Apple**. Если macOS блокирует запуск, убедитесь, что вы скачали приложение из официального выпуска. Затем выберите **Системные настройки → Конфиденциальность и безопасность → Всё равно открыть**.
2. **Предоставьте разрешения.** Микрофон нужен для записи речи. «Универсальный доступ» позволяет приложению вставлять текст. «Мониторинг ввода» позволяет отслеживать нажатия горячих клавиш. Разрешение «Распознавание речи» требуется только встроенному механизму Apple. Разрешение «Запись экрана» необязательно и нужно для создания снимков экрана.
3. **Выберите модель.** Откройте настройки из строки меню и скачайте локальную модель с поддержкой вашего языка. Попробуйте диктовку в приложении «Заметки». Для отмены нажмите <kbd>Esc</kbd>. Если вставить текст не удалось, скопируйте последний результат через строку меню.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> Возможности

- **Редактирование диктовки.** Удаляйте слова-паразиты и повторы прямо на Mac. Добавляйте имена и технические термины в свой словарь.
- **Перевод во время диктовки.** Назначьте отдельное сочетание клавиш для вставки переведённого текста. Совместимую модель ИИ можно запускать локально с помощью Ollama.
- **Копирование текста с изображения.** Выделите область экрана, чтобы извлечь текст или считать QR-код. Apple Vision обрабатывает изображение на вашем Mac.
- **Выбор способа записи.** Включите режим, в котором одно нажатие начинает запись, а следующее останавливает её. Также можно подключить пульт Xiaomi Bluetooth Voice Remote 2 или 2 Pro.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Выбор локальной модели

| Модель | Размер загрузки | Для чего подходит |
| --- | ---: | --- |
| **SenseVoice** | 164 МБ | Путунхуа, кантонский, английский, японский и корейский языки |
| Paraformer | 244 МБ | Путунхуа с английскими словами, без знаков препинания |
| Parakeet TDT v3 | 488 МБ | 25 европейских языков |
| FireRedASR2 | 521 МБ | Путунхуа и английский, без знаков препинания |
| Qwen3-ASR 0.6B | 879 МБ | Диктовка на разных языках с расстановкой знаков препинания, повышенное потребление памяти |

Размеры указаны приблизительно. Начните с SenseVoice, если модель поддерживает ваш язык. Остальные четыре модели экспериментальные. Чтобы сравнить модели, продиктуйте каждой одни и те же предложения своим голосом. Смена языка интерфейса не меняет язык распознавания.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Какие данные покидают ваш Mac?

При локальном распознавании аудио остаётся на вашем Mac. В приложении нет аналитики, и оно не сохраняет записи. Для облачного распознавания нужно дать отдельное разрешение каждому провайдеру. Ему также могут передаваться подсказки из вашего словаря. При отмене диктовки отозвать уже отправленное аудио невозможно. Если включить облачное редактирование или перевод, распознанный текст будет отправляться выбранному сервису даже при локальном распознавании. Учётные данные хранятся в Связке ключей macOS.

**Ранняя предварительная версия.** Некоторые приложения не поддерживают прямую вставку текста. В поля для паролей текст не вставляется. Помимо английской версии и версии на упрощённом китайском языке, есть ещё восемь переводов. Они выполнены автоматически и пока не проверены носителями языка.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> Локальный API

По умолчанию API для разработчиков выключен. Он принимает подключения только с этого Mac. [Локальный API](../../cadenza/docs/LOCAL-API.md) · [Оборудование](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>Сборка из исходного кода</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [Сборка из исходного кода (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[Участие в проекте](../../CONTRIBUTING.md) · [Сообщить о проблеме безопасности конфиденциально](../../SECURITY.md)

[MIT](../../LICENSE) · [Конфиденциальность](../../cadenza/PRIVACY.md) · [Условия](../../cadenza/TERMS.md) · [Сторонние компоненты](../../cadenza/THIRD_PARTY_NOTICES.md)
