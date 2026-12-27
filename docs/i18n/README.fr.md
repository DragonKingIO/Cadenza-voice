<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/fr-dark.webp">
    <img src="../../cadenza/docs/branding/readme/fr-light.webp" alt="Cadenza — Parlez là où vous écrivez." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <a href="README.es.md" title="Español">Español</a> · <b>Français</b> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Télécharger pour Mac</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Site web (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Guide (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">Démo de 15 s (EN)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Revenez en haut du dépôt et cliquez sur Star"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Ajouter une étoile à Cadenza sur GitHub" height="20" align="middle"></a>
</p>

**Cadenza transforme votre voix en texte à l’emplacement du curseur.** Cliquez dans une note, un message ou un e-mail. Maintenez la touche <kbd>⌥ Option</kbd> de gauche enfoncée, parlez, puis relâchez-la. Avec un modèle local, vous pouvez dicter hors ligne, sans compte.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="Onde en peluche pendant l’enregistrement"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · Sur les Mac compatibles équipés d’une puce Apple, Qwen3-ASR peut utiliser Metal pour la dictée hors ligne et distinguer, grâce au contexte, les mots de prononciation proche dans les phrases courtes en mandarin. Les Mac Intel et le mode monothread utilisent le processeur.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Votre première dictée

1. **Installez l’app.** Ouvrez le fichier DMG, faites glisser l’app dans le dossier Applications, puis lancez-la depuis ce dossier. Cette préversion porte une signature ad hoc et **n’est pas notariée**. Si macOS bloque son ouverture, vérifiez que vous l’avez téléchargée depuis la page officielle de la version avant de choisir **Réglages Système → Confidentialité et sécurité → Ouvrir quand même**.
2. **Accordez les autorisations.** Le microphone capte votre voix. L’autorisation d’accessibilité permet à l’app d’insérer du texte. La surveillance de l’entrée permet de détecter le raccourci clavier. Seul le moteur intégré d’Apple nécessite l’autorisation de reconnaissance vocale. L’autorisation d’enregistrement de l’écran est facultative et sert aux captures d’écran.
3. **Choisissez un modèle.** Ouvrez les réglages depuis la barre des menus et téléchargez un modèle local qui prend en charge votre langue. Essayez-le dans Notes. Appuyez sur <kbd>Esc</kbd> pour annuler. Si l’insertion échoue, copiez le dernier résultat depuis la barre des menus.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> Ce que vous pouvez faire

- **Nettoyer le texte dicté.** Supprimez localement les mots de remplissage et les répétitions. Ajoutez des noms propres et des termes techniques à votre vocabulaire.
- **Traduire en parlant.** Attribuez un raccourci distinct à l’insertion du texte traduit. Vous pouvez exécuter un modèle d’IA compatible en local avec Ollama.
- **Copier le texte d’une image.** Sélectionnez une zone de l’écran pour en extraire le texte ou lire un code QR. Apple Vision fonctionne sur votre Mac.
- **Changer de mode d’enregistrement.** Passez au mode qui permet de démarrer l’enregistrement d’une pression et de l’arrêter d’une autre, ou jumelez une télécommande Xiaomi Bluetooth Voice Remote 2 ou 2 Pro.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Choisir un modèle local

| Modèle | Taille du téléchargement | Usage recommandé |
| --- | ---: | --- |
| **SenseVoice** | 164 Mo | Mandarin, cantonais, anglais, japonais et coréen |
| Paraformer | 244 Mo | Mandarin mêlé de mots anglais, sans ponctuation |
| Parakeet TDT v3 | 488 Mo | 25 langues européennes |
| FireRedASR2 | 521 Mo | Mandarin et anglais, sans ponctuation |
| Qwen3-ASR 0.6B | 879 Mo | Dictée multilingue avec ponctuation, consommation de mémoire plus élevée |

Les tailles sont approximatives. Commencez par SenseVoice s’il prend en charge votre langue. Les quatre autres modèles sont expérimentaux. Comparez les modèles en dictant les mêmes phrases avec votre propre voix. Changer la langue de l’interface ne modifie pas la langue de reconnaissance.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Quelles données quittent votre Mac ?

Avec la reconnaissance locale, l’audio reste sur votre Mac. L’app ne collecte aucune donnée d’analyse et ne conserve pas les enregistrements. La reconnaissance dans le cloud nécessite votre autorisation pour chaque fournisseur et peut aussi transmettre des indications de vocabulaire. L’annulation ne permet pas de récupérer l’audio déjà envoyé. Les fonctions facultatives d’amélioration du texte et de traduction dans le cloud envoient le texte reconnu au service choisi, même si la reconnaissance est locale. Vos identifiants restent dans le trousseau de macOS.

**Préversion initiale.** Certaines apps ne prennent pas en charge l’insertion directe. Les champs de mot de passe sont exclus. Les huit versions autres que l’anglais et le chinois simplifié ont été traduites automatiquement et attendent une relecture par des locuteurs natifs.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> API locale

L’API de développement est désactivée par défaut et accepte uniquement les connexions depuis ce Mac. [API locale](../../cadenza/docs/LOCAL-API.md) · [Matériel](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>Compiler à partir des sources</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [Compiler à partir des sources (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[Contribuer](../../CONTRIBUTING.md) · [Signaler un problème de sécurité en privé](../../SECURITY.md)

[MIT](../../LICENSE) · [Confidentialité](../../cadenza/PRIVACY.md) · [Conditions](../../cadenza/TERMS.md) · [Mentions relatives aux tiers](../../cadenza/THIRD_PARTY_NOTICES.md)
