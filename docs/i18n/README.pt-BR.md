<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/pt-BR-dark.webp">
    <img src="../../cadenza/docs/branding/readme/pt-BR-light.webp" alt="Cadenza — Fale onde você digita." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <b>PT-BR</b> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Baixar para Mac</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Site (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Guia (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">Demonstração de 15 s (EN)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Volte ao topo do repositório e clique em Star"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Dê uma estrela ao Cadenza no GitHub" height="20" align="middle"></a>
</p>

**O Cadenza transforma sua fala em texto onde está o cursor.** Clique em uma nota, mensagem ou e-mail. Mantenha pressionada a tecla <kbd>⌥ Option</kbd> esquerda, fale e solte a tecla. Com um modelo local, você pode ditar offline sem precisar de uma conta.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="Onda de pelúcia durante a gravação"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · Em Macs compatíveis com chip da Apple, o Qwen3-ASR pode usar o Metal para ditado offline e distinguir pelo contexto palavras com sons parecidos em frases curtas em mandarim. Macs com Intel e o modo de uma única thread usam a CPU.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Seu primeiro ditado

1. **Instale o app.** Abra o DMG, arraste o app para a pasta Aplicativos e abra-o por lá. Esta versão preliminar tem assinatura ad hoc e **não foi autenticada pela Apple**. Se o macOS bloquear o app, verifique se o download veio da página oficial de lançamentos antes de selecionar **Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim**.
2. **Conceda as permissões.** O microfone capta sua fala. A permissão de Acessibilidade permite que o app insira texto. O Monitoramento de Entrada detecta o atalho. Apenas o mecanismo integrado da Apple precisa da permissão de Reconhecimento de Fala. A permissão de Gravação de Tela é opcional e serve para capturas de tela.
3. **Escolha um modelo.** Abra os ajustes pela barra de menus e baixe um modelo local compatível com seu idioma. Experimente no app Notas. Pressione <kbd>Esc</kbd> para cancelar. Se a inserção falhar, copie o último resultado pela barra de menus.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> O que você pode fazer

- **Refinar o ditado.** Remova palavras de preenchimento e repetições no próprio Mac. Adicione nomes e termos técnicos ao seu vocabulário.
- **Traduzir enquanto fala.** Defina um atalho separado para inserir o texto traduzido. Você pode executar um modelo de IA compatível localmente com o Ollama.
- **Copiar texto de uma imagem.** Selecione uma área da tela para extrair texto ou ler um código QR. O Apple Vision funciona no próprio Mac.
- **Mudar a forma de gravar.** Alterne para o modo em que um toque inicia a gravação e outro a encerra ou emparelhe um controle remoto Xiaomi Bluetooth Voice Remote 2 ou 2 Pro.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Escolha um modelo local

| Modelo | Download | Mais indicado para |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | Mandarim, cantonês, inglês, japonês e coreano |
| Paraformer | 244 MB | Mandarim com palavras em inglês, sem pontuação |
| Parakeet TDT v3 | 488 MB | 25 idiomas europeus |
| FireRedASR2 | 521 MB | Mandarim e inglês, sem pontuação |
| Qwen3-ASR 0.6B | 879 MB | Ditado multilíngue com pontuação e maior consumo de memória |

Os tamanhos são aproximados. Comece pelo SenseVoice se ele for compatível com seu idioma. Os outros quatro modelos são experimentais. Compare os modelos ditando as mesmas frases com sua própria voz. Alterar o idioma da interface não muda o idioma do reconhecimento de fala.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Quais dados saem do seu Mac?

Com o reconhecimento local, o áudio permanece no seu Mac. O app não coleta dados de análise de uso nem salva gravações. O reconhecimento na nuvem exige permissão para cada provedor e também pode enviar sugestões de vocabulário. Cancelar o ditado não desfaz o envio do áudio já transmitido. Os recursos opcionais de refinamento e tradução na nuvem enviam o texto reconhecido ao serviço escolhido, mesmo com o reconhecimento local. As credenciais permanecem nas Chaves do macOS.

**Versão preliminar em fase inicial.** Alguns apps não permitem a inserção direta de texto. Os campos de senha ficam de fora. Além das versões em inglês e chinês simplificado, há oito traduções geradas automaticamente que ainda aguardam revisão por falantes nativos.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> API local

A API para desenvolvedores vem desativada e só aceita conexões deste Mac. [API local](../../cadenza/docs/LOCAL-API.md) · [Hardware](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>Compilar a partir do código-fonte</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [Compilar a partir do código-fonte (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[Contribuir](../../CONTRIBUTING.md) · [Relatar um problema de segurança em particular](../../SECURITY.md)

[MIT](../../LICENSE) · [Privacidade](../../cadenza/PRIVACY.md) · [Termos](../../cadenza/TERMS.md) · [Avisos de terceiros](../../cadenza/THIRD_PARTY_NOTICES.md)
