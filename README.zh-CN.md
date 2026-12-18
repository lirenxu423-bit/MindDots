<p align="center"><img src="docs/icon.png" width="108" alt="MindMyFiles 图标"></p>
<h1 align="center">MindMyFiles</h1>
<p align="center"><strong>记得做过什么，就能顺着线索找回那次工作。</strong></p>
<p align="center">macOS 26 及以上 · Apple 芯片 · Swift · 简体中文界面 · <a href="README.md">English</a></p>

存文件时按客户分，半年后却想按渠道找。方案在项目文件夹，需求在下载目录，复盘在另一处。好不容易搜到三份“最终版”，又不知道该用哪份。

MindMyFiles 在本机索引你选择的文件夹，把分散的资料按用途组合起来，标明关联依据和版本线索。文件留在原位，需要时点一下文件夹图标就能在 Finder 中定位。

![选中一份新品方案，查看分布在不同分组中的相关资料](docs/preview.png)

*应用实拍，使用项目内的 [12 份虚构资料](Samples)。*

## [下载 MindMyFiles 9.5 Mac 安装包](https://github.com/lirenxu423-bit/MindMyFiles/releases/download/v9.5/MindMyFiles-9.5-arm64.dmg)

**Apple 芯片 · macOS 26 或更新系统 · 简体中文界面** · [发布记录与校验值](https://github.com/lirenxu423-bit/MindMyFiles/releases/latest)

打开 DMG，将 MindMyFiles 拖入「应用程序」，推出磁盘，再启动已安装的应用。此版本使用临时签名，**未经 Apple 公证**，首次启动可能被 macOS 拦截。遇到拦截可按下文说明在本机编译。试用样例无需 API 密钥。

发布版使用 [Sparkle](https://sparkle-project.org/) 每天自动检查一次更新，默认安装前询问。右键点菜单栏的「资料」，选「检查更新…」立即检查，或在「软件更新」中管理自动检查与自动安装。更新清单和更新包均有签名。[了解更新机制](docs/UPDATES.md)

## 从源码构建

准备一台运行 macOS 26 或更新系统的 Apple 芯片 Mac。安装包含 Swift 和 macOS 26 SDK 的 Xcode 或命令行工具。将源码解压到个人主目录下，在项目目录运行以下命令。

```sh
bash build.sh
open build/MindMyFiles.app
```

默认源码构建不含自动更新，只做本地临时签名。此预览版未经 Developer ID 签名和 Apple 公证。应用常驻菜单栏，体验以下功能无需配置 API 密钥。

## 先用样例试一遍

1. 首次启动点 **选择文件夹**，选中项目中的 **Samples**。以后可在「收录范围」调整。
2. 在右上角输入 **青岚咖啡**。本次样例测试搜到 5 份资料，涵盖品牌介绍、需求、方案、执行和复盘。
3. 清空搜索，切到 **关联图谱**，选中 **青岚咖啡_春季上新_小红书方案**。沿着连线找相关资料，查看关联原因。眼睛用于预览，文件夹在 Finder 定位原件，星标用于收藏。

## 它怎样适应你的工作变化

- **本机检索**　两个视图共用搜索。除文件名外，还能搜索已提取的正文，支持的格式可定位到原文页。能收录的文件不一定能提取正文。
- **自动分组**　本地规则识别主题和版本线索。你可以先预览，再决定使用哪一份。
- **从使用中学习**　开启学习后，系统会参考搜索后打开的结果、手动纠正等信号，调整推荐。
- **定期复查分类**　可选的 DeepSeek 自主反思每周检查变化，每月复盘整体结构。模型根据筛选后的分组统计，从本机给出的有限选项里提出调整。本机会验证建议，保护核心关注。你能查看报告、撤回调整。样本充足且搜索效果连续两周下降时，系统会自动回退。

这里的自进化指分类和推荐策略的变化，不会重新训练模型，也不会因反思而挪动文件。启用 DeepSeek 前请阅读[数据与云端设置](docs/PRIVACY.md)，API 调用可能产生费用。

## 运行测试

```sh
bash build.sh test
```

请在已登录的 macOS 图形桌面中运行。测试使用独立应用和临时资料，禁止调用 DeepSeek，覆盖检索、连线路径、文件操作及策略回退等功能，并生成 `build/preview.png`。构建产物不会进入 Git 仓库。

## 开源许可

本项目采用 [MIT 许可](LICENSE)。发布包包含 Sparkle 及其独立许可声明。
