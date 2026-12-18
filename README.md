<p align="center"><img src="docs/icon.png" width="108" alt="MindMyFiles icon"></p>
<h1 align="center">MindMyFiles</h1>
<p align="center"><strong>Find the work you remember, even when you’ve forgotten the filename.</strong></p>
<p align="center">macOS 26+ · Apple silicon · Swift · Simplified Chinese interface · <a href="README.zh-CN.md">简体中文</a></p>

You saved a proposal by client. Six months later, you need it by campaign, along with the brief, the review and the version you actually sent. They live in different folders, and three of them say “final”.

MindMyFiles indexes folders you choose, groups related material and shows why files belong together. Leave the originals where they are. Open any result in Finder when you need the file.

![MindMyFiles relationship view with a proposal selected and related files grouped by purpose](docs/preview.png)

*Captured from the app using the 12 fictional documents in [Samples](Samples).*

## [Download MindMyFiles 9.5 for Mac](https://github.com/lirenxu423-bit/MindMyFiles/releases/download/v9.5/MindMyFiles-9.5-arm64.dmg)

**Apple silicon · macOS 26 or later · Simplified Chinese UI** · [Release notes and checksums](https://github.com/lirenxu423-bit/MindMyFiles/releases/latest)

Open the DMG, drag MindMyFiles to Applications, eject the disk, then launch the installed app. This build is ad-hoc signed and **not notarized by Apple**. macOS may block first launch. If so, use the local build instructions below. No API key is needed to try the sample files.

The distributed app uses [Sparkle](https://sparkle-project.org/) to check for updates daily. Right-click the menu bar icon and choose **检查更新…** to check now or **软件更新** to adjust automatic checks and opt into automatic installation. Both the feed and update ZIP are signed. [How updates work](docs/UPDATES.md)

## Build from source

Use an Apple silicon Mac running macOS 26 or later, with Xcode or Command Line Tools providing Swift and the macOS 26 SDK. Download the source, extract it under your home folder, and run these commands from the project directory.

```sh
bash build.sh
open build/MindMyFiles.app
```

The default build runs locally without the updater. This preview has no Developer ID signature or Apple notarization. The app uses the macOS menu bar. No API key is needed for the walkthrough.

## Try the sample project

1. Click **选择文件夹** and select the included **Samples** folder. You can change sources later under **收录范围**.
2. Type **青岚咖啡** in the top-right search field. The sample run returned five files across the launch project.
3. Clear the search, switch to **关联图谱**, and select **青岚咖啡_春季上新_小红书方案**. Follow a connection to the brief or review and inspect the reason. Use the eye to preview, the folder to reveal in Finder, or the star to save a favorite.

## How it adapts

- **Search locally.** Both views share search. Match names and extracted text, then jump to source pages where supported. A file can be indexed even when its text cannot be extracted.
- **Discover relationships.** Local rules group documents by topic and surface version clues. Compare candidates before choosing a final copy.
- **Learn from use.** When learning is enabled, activity such as opening search results and correcting groups helps tune suggestions.
- **Review the rules.** Optional DeepSeek reflection checks for changes weekly and takes a broader look monthly. The model receives filtered group statistics and chooses from a limited set of adjustments. Local checks protect pinned topics. You can inspect and undo decisions. With enough usage data, two consecutive weeks of worse search outcomes trigger a rollback.

Reflection adjusts how the app organizes its views. It does not retrain a model or move your files. See [data and cloud settings](docs/PRIVACY.md) before enabling DeepSeek. API usage may incur charges.

## Build and verify

```sh
bash build.sh test
```

Run from a logged-in graphical macOS session. Tests launch a separate app with temporary fixtures, block DeepSeek calls, exercise search, graph routing, file actions and rollback, and generate `build/preview.png`. Build outputs are ignored by Git.

Start with [shared search](Sources/SharedSearch.swift), [relationships](Sources/BoardLinks.swift), [reflection rules](Sources/ReflectionPlan.swift) or the [sample test](Tests/SampleTests.swift).

## License

[MIT](LICENSE). The distributed app includes Sparkle and its license notices.
