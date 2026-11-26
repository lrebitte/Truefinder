<p align="center"><img src="site/assets/icon-256.png" width="128" alt="Truefinder icon"></p>

<h1 align="center">Truefinder</h1>
<p align="center"><b>A Windows Explorer for your Mac.</b><br>
Free, signed and notarized by Apple, updates itself. In 13 languages.</p>

<p align="center"><a href="https://truefinder.app"><b>Download at truefinder.app</b></a> · <a href="https://github.com/sponsors/lrebitte">♥ Sponsor</a></p>

<p align="center"><img src="docs/demo.gif" width="760" alt="Truefinder em ação: lista em Detalhes, busca, Uso do disco, Monitor e Mesa de trabalho"></p>

> Eu criei um gerenciador de arquivos para o Mac que realmente funciona, você vai perceber a diferença. Agora você vai buscar o que você quiser e os arquivos serão exibidos como deveria. Estou tornando este projeto público para quem quiser contribuir.
>
> *I built a file manager for the Mac that really works, and you will notice the difference. Now you can search for anything you want and your files show up the way they should. I'm making this project public for anyone who wants to contribute.*

---

Truefinder is a file manager for macOS 15+ for people who miss the Windows Explorer, or just want more control on the Mac. It does not replace the Finder; it sits next to it.

## Features

- **Tabs and a folder tree from the disk root**, like `C:\` on Windows.
- **Real search**, by name and content, in every subfolder: `.pfx` / `*.pfx` by extension, `"exact"` words, wildcards (`rel*2026 foto?.jpg`), `OR`, `-exclude`, and filters such as `type:pdf`, `date:today`, `size:>10MB`.
- **Batch rename** (find and replace, numbering, prefix, suffix, with preview) and F2 to rename inline.
- **Copy with progress** (speed, time left, replace / skip / keep both) and ⌘Z to undo.
- **Photo and video viewer** with real thumbnails.
- **Disk Usage**: find what takes up space and send it to the Trash.
- **Monitor**: CPU, memory, disk, network and processes, live.
- **Disk Details**: brand and model, SMART health, partitions, APFS volumes and swap.
- **Desk**: your home page with apps, folders, favorites and your own sections, organized by dragging.
- **Open in Terminal** at the selected folder, with the file name already typed.
- **Localized** in Portuguese (Brazil), English, Spanish, French, German, Italian, Russian, Japanese, Korean, Simplified and Traditional Chinese, Arabic and Hindi. Picked automatically from the Mac's language, or chosen in Settings.

## Privacy

Truefinder reads your files only to show them to you. It sends nothing anywhere: the only network request is the update check, which downloads a public file ([`appcast.xml`](https://github.com/lrebitte/Truefinder-releases/blob/main/updates/appcast.xml)). That is the reason this code is open: you can check it.

## Building

Requirements: Xcode 26 or later, macOS 15 or later.

1. Open `Truefinder.xcodeproj`.
2. In **Signing & Capabilities**, choose your own team (the project uses the author's team).
3. Run the `Truefinder` scheme.

Dependencies come from Swift Package Manager ([Sparkle](https://sparkle-project.org) for updates). Official releases are built with `scripts/release.sh` (see [RELEASE.md](RELEASE.md), in Portuguese), which only works with the author's signing account and update key.

## Contributing

Bug reports, ideas and translation fixes are welcome in [Issues](../../issues). The translations other than Portuguese were machine-assisted, so corrections from native speakers are especially appreciated: they live in [`Truefinder/Localizable.xcstrings`](Truefinder/Localizable.xcstrings).

## Support

<p align="center">
  <a href="https://github.com/sponsors/lrebitte"><img src="https://img.shields.io/badge/Sponsor%20Truefinder-%E2%9D%A4-ea4aaa?style=for-the-badge&logo=githubsponsors&logoColor=white" alt="Sponsor Truefinder on GitHub" height="44"></a>
</p>

<table align="center">
  <tr>
    <td align="center">☕<br><b>Buy me a coffee</b><br><sub>a one-time thank-you</sub></td>
    <td align="center">🛠️<br><b>Keep it growing</b><br><sub>new features and fixes</sub></td>
    <td align="center">🌍<br><b>More languages</b><br><sub>reviews by native speakers</sub></td>
  </tr>
</table>

<p align="center">Truefinder is <b>free, open source and has no ads</b>.<br>
If it saves you time, a sponsorship of any size keeps it alive. ♥<br>
<sub>Can't sponsor? A ⭐ on this repository helps a lot too.</sub></p>

## License

The source code is licensed under the [GNU General Public License v3.0](LICENSE): you may use, study, change and share it, and any distributed version that includes it must also be open source under the same license.

The **Truefinder name and icon** are not covered by this license. If you publish a modified version, please give it a different name and icon.

---

Made by [Leonardo Rebitte](https://www.linkedin.com/in/rebitte/) · macOS is a trademark of Apple Inc. Windows is a trademark of Microsoft Corporation.
