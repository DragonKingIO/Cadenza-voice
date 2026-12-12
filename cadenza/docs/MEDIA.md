# Images and the intro video

## Images

- The README uses light and dark banners in `branding/readme/`. Each language pair uses the name and tagline from the matching app localization. The microphone illustration and plush icons are shared with the [project website](https://github.com/DragonKingIO/cadenza-site/tree/main/public/plush). The capsule shows the public recording indicator.
- Keep both top-level READMEs and the eight translations under `docs/i18n/` linked to one another. Verify images and links from the directory of each document.
- The separate 1200×630 images for GitHub social sharing are in `branding/social-preview/`.
- Interface screenshots live in `images/`. They are rendered by the app's own preview tool, which uses a temporary
  configuration, so they contain nothing about any real user:

  ```sh
  "$BIN" --preview-brand-page=engines --preview-engine-tab=local --preview-brand-width=900 \
         --preview-brand-output=/tmp/local.png --preview-brand-height=640 --ui-language=en
  ```

  The off-screen render shows the selected sidebar row as a black block, so crop to the content area (everything right of the
  sidebar) before publishing. Do not publish a preview that shows a permission warning or scripted results (for example the
  model comparison sheet in preview mode uses made-up recognition output).
- Keep each image under about 300 KB, and write alt text.

## Intro video

Where to host it, and why:

| Place | Recommendation |
|---|---|
| **The website** | A short version (about 90 seconds or less, H.264 MP4, ideally under 20 MB) in `public/video/` of the website repository, played by a `<video preload="none" poster=...>` element. Nothing loads until the visitor presses play, and no third-party script is involved, which keeps the site's "no tracking" promise. |
| **YouTube and Bilibili** | The full-length version, for reach (Bilibili for Chinese-speaking viewers). Link to it from the website with a poster image rather than an embedded player, because an embedded player loads the platform's scripts. |
| **The GitHub README** | A poster image that links to the video. Alternatively drag a short MP4 (under 100 MB) into the README editor on GitHub; it is hosted by GitHub and plays inline, and it does not live in the repository. |
| **Never** | Commit video files to the Git repositories: a file can never be removed from history, and clones become slow. |

The README links the recording indicator and the demo text to the self-hosted 15-second MP4. The website has English and Simplified Chinese versions of the video.
