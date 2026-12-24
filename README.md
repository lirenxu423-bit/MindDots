<p align="center"><img src="docs/icon.png" width="108" alt="MindDots icon"></p>
<h1 align="center">MindDots</h1>
<p align="center"><strong>Connect the dots. Discover more.</strong></p>
<p align="center">macOS 26+ · Apple silicon · Swift · Simplified Chinese interface · <a href="README.zh-CN.md">简体中文</a></p>

**Start with one proposal. Recover the whole project.** MindDots (formerly MindMyFiles) is a local-first file search app for macOS. Choose folders and it indexes names, paths and extracted text. A visual graph connects briefs, proposals and reviews across folders. Click a label to see why two documents belong together. Your files stay where they are.

**Your categories can evolve with your work.** With optional AI self-improvement, DeepSeek periodically suggests changes to classification and ranking based on usage patterns. Your Mac tests the rules against your library before applying them. You can inspect and undo changes.

[Download for Mac](https://github.com/lirenxu423-bit/MindDots/releases/download/v9.10/MindDots-9.10-arm64.dmg) · [Try the example](#follow-one-proposal) · [How the AI adapts](#how-the-ai-adapts) · [Privacy](docs/PRIVACY.md)

## Why I built it

I had a launch proposal due the next morning. I remembered a campaign where plenty of people claimed a coupon but far fewer redeemed it in store. I needed the plan, the results and an idea from another brand. Three things slowed me down in Finder.

| Where I got stuck | What MindDots does |
| --- | --- |
| I filed by client. Now I need everything for one channel, including a brief in Downloads and an attachment saved elsewhere. | Index selected folders automatically. View the same original by brand, project or channel without making copies or tagging each file. |
| I remembered the outcome but forgot the filename. | Search extracted text, jump to a page or worksheet where supported, or let optional DeepSeek turn a task into terms for local retrieval. |
| I found three “final” decks and still had to reconstruct the project. | See why each file is connected. Compare the recommended version, last edit and confirmed final. Preview a result or reveal the original in Finder. |

## Follow one proposal

![MindDots 9.7 showing the selected coffee proposal, related launch materials and a reference from another brand](docs/preview.png)

Start with the blue coffee proposal. Its brand links lead to a brief, a checklist and a review recording **240 coupon claims and 72 in-store redemptions**. The pink reference points across brands to a tea campaign on the same channel. Its review suggests including a store map. Now the next brief has two concrete questions. How can customers find the store more easily? How will we measure redemption?

The brands and numbers are fictional. Try the [12 sample files](Samples) locally without an API key.

1. Extract the [source archive](https://github.com/lirenxu423-bit/MindDots/archive/refs/tags/v9.10.zip) and select its **Samples** folder using **选择文件夹**.
2. Search for **青岚咖啡**. Our test found five files. Clear the query and select **青岚咖啡_春季上新_小红书方案** in **关联图谱**. The graph shows five related files, including a cross-brand reference. Click a reason to inspect the connection.
3. Under **我的收藏**, choose **＋ → 品牌 → 青岚咖啡** to save the brand. Select it and search for **方案**. Switch to **三栏浏览**. Both views keep the same sidebar, topic, query and filters. Save a filter to reuse it as new files arrive.

**Recent updates** · Choose **最近更新** in either view to see files created or modified in the last seven calendar days, newest first. Pick **PPT / Keynote** to find a new deck without knowing its name. Today’s files show **新增** for new files or **更新** for edits to older files. Dates come from the file system. **最近使用** still lists what you opened. Only configured sources are included. Project output folders are supported and common build and working folders are filtered out.

**Favorites** · Open **我的收藏** to filter by file, folder or topic, search within favorites and change the sort order.

**Copy files** · Select a file in Favorites, the graph, the file list or the three-column browser. Press **⌘C** and paste with **⌘V** in an app that accepts files, such as Feishu. The selection stays in effect if the pointer moves to another row. Use **⌥⌘C** to copy paths. When editing text, **⌘C** still copies text.

Drag from empty space in the graph, file list or three-column browser to select multiple files. In MindDots, **⌘V** opens a destination folder chooser. **⌘Delete** asks before moving originals to the Trash. Deleting external originals is disabled by default.

**HTML previews** · Click the eye icon to view a local HTML file in WebKit. Use **⌘+** and **⌘−** to zoom, and **⌘0** to fit the window. The preview runs local page scripts and loads supported assets from the document folder. Choose **打开原件** if the page needs online resources.

## How the AI adapts

Imagine your work shifts from pitching to measuring campaigns. You start opening reviews alongside execution checklists. With learning enabled, the app can discover that pairing from repeated use. Optional DeepSeek reflection also checks whether your topic list still fits the work you do.

| Stage | What happens |
| --- | --- |
| Observe locally | Count changes to the collection, recent visits, favorites, results opened after a search and any corrections. |
| Review periodically | Check for changes weekly and review the structure monthly. Deduplicate eligible files locally. Skip cloud calls for fewer than three eligible samples or an unchanged scheduled summary. |
| Propose changes | DeepSeek receives filtered group statistics and a list of options. It can **promote a topic, split a broad group, merge overlapping groups or fade a dormant topic**. Reflection excludes raw text, file paths and individual queries. |
| Test on your Mac | Simulate the changes against your library. Protect core topics and locked classifications. A split needs at least eight distinct files. A merge requires at least 80% overlap. Apply up to three changes per round, possibly none. |
| Check the outcome | Compare the week before a change with the next two weeks using search-to-open rates and corrections. If each week has at least ten searches and both later weeks meet the regression criteria, roll back and pause reflection. |

For example, a topic with only five distinct files stays in its existing group even if the model recommends a split. Open **设置 → 自主学习 → 反思报告** to see accepted and withheld changes. Use **回退反思策略** to undo a policy. The app adjusts classification and ranking rules. Files stay in place and model weights stay unchanged.

**Cloud reflection is off by default.** It requires your own DeepSeek key, local learning, automatic adjustments, cloud search and an eligible scope. Enable **DeepSeek 自主反思** separately. Question-only mode blocks reflection. External folders are excluded from automatic cloud excerpts, so the sample walkthrough demonstrates local features. API fees may apply. [Privacy settings](docs/PRIVACY.md) · [Decision thresholds](Sources/ReflectionPlan.swift) · [Local validation](Sources/Reflection.swift)

## What updates automatically?

- **Your index.** Choose folders on first launch or skip setup. The app watches selected folders while running, rescans periodically and refreshes on launch. It does not scan the entire Mac by default or sign in to chat services to fetch attachments. Hidden folders, caches, some sensitive files and unsupported formats are skipped. Text extraction depends on the file type.
- **The app.** The GitHub build checks daily for signed releases and asks before installation by default. A source commit alone does not trigger an update.

## [Download MindDots 9.10 for Mac](https://github.com/lirenxu423-bit/MindDots/releases/download/v9.10/MindDots-9.10-arm64.dmg)

**Apple silicon · macOS 26 or later · Simplified Chinese UI** · [Release notes and checksums](https://github.com/lirenxu423-bit/MindDots/releases/latest)

**Already using MindMyFiles?** Right-click the menu bar folder and choose **检查更新…** to upgrade in place. Keep your library and preferences without installing a second copy.

For a new installation, open the DMG, drag MindDots to Applications, eject the disk, then launch the installed app. This build is ad-hoc signed and **not notarized by Apple**. macOS may block first launch. If so, use the local build instructions below. No API key is needed to try the sample files.

The distributed app uses [Sparkle](https://sparkle-project.org/) to check for updates daily. Right-click the menu bar icon and choose **检查更新…** to check now or **软件更新** to adjust automatic checks and opt into automatic installation. Both the feed and update ZIP are signed. [How updates work](docs/UPDATES.md)

## Build from source

Use an Apple silicon Mac running macOS 26 or later, with Xcode or Command Line Tools providing Swift and the macOS 26 SDK. Download the source, extract it under your home folder, and run these commands from the project directory.

```sh
bash build.sh
open build/MindDots.app
```

The default build runs locally without the updater. This preview has no Developer ID signature or Apple notarization. The app uses the macOS menu bar. No API key is needed for the walkthrough.

## Build and verify

```sh
bash build.sh test
```

Run from a logged-in graphical macOS session. Tests launch a separate app with temporary fixtures, block DeepSeek calls, exercise search, graph routing, file actions and rollback, and generate `build/preview.png`. Build outputs are ignored by Git.

Start with [shared search](Sources/SharedSearch.swift), [relationships](Sources/BoardLinks.swift), [reflection rules](Sources/ReflectionPlan.swift) or the [sample test](Tests/SampleTests.swift).

## License

[MIT](LICENSE). The distributed app includes Sparkle and its license notices.
