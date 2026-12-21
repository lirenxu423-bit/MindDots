# Data and cloud settings · 数据与云端设置

## Local use · 本机使用

Choose individual folders for read-only indexing. MindDots may save filenames, paths, extracted text, search indexes and learning signals locally. External sources are excluded from automatic cloud excerpts. The app-managed library can also hold original files. Back them up before removing app data.

选择具体文件夹后，应用会在本机建立只读索引，可能保存文件名、路径、提取的正文、索引及学习记录。外部来源不参与自动云端短摘。应用管理的资料库里可能有原件，清理应用数据前请先备份。

### File operations · 文件操作

External originals are protected by default. Under Settings → Sources, you can allow moving originals to macOS Trash separately for each source. This requires confirmation for each operation. Moving a synced file to Trash may affect other devices. Excluding an external file leaves the original in place. Trashing a Finder alias removes the alias alone.

MindDots 默认保护外部原件。进入「设置 → 资料来源」，可为每个来源分别勾选「允许删除原件」。每次移到系统废纸篓前仍需确认，删除同步盘文件可能影响其他设备。「从收录范围排除」保留原件，删除快捷方式只移除替身本身。

Use ⌘Z to undo the latest batch edit in the current session. Restoration requires the original directory and a free destination path. After quitting MindDots, use Finder to recover trashed files.

在当前会话按 ⌘Z 可撤销最近一次批量编辑。恢复文件时原目录须仍存在，且原路径没有被占用。退出应用后可在访达的废纸篓中恢复文件。

MindDots keeps the original identifiers so upgrades reuse existing data and settings.

改名后保留原有标识，继续使用已有资料和设置。

- App data and library · 数据与资料库　`~/Library/Application Support/app.mindmyfiles.mac/`
- Preferences · 偏好设置　`app.mindmyfiles.mac`
- Optional API key · 可选密钥　macOS Keychain / `app.mindmyfiles.mac.deepseek`

## DeepSeek

Typing in search matches locally. With your own key and the corresponding settings enabled, the following requests may leave your Mac. API charges are billed by the provider.

输入搜索词时在本机匹配。配置自己的密钥并启用对应选项后，以下信息可能发送给 DeepSeek，费用以服务商账单为准。

| Action / 操作 | What can be sent / 可能发送的内容 |
| --- | --- |
| Submit a task / 回车提交任务 | Question and eligible short excerpts, or just the question in question-only mode / 问题与符合范围的候选短摘，可切换为仅发问题 |
| Classify / 智能分类 | Previewed text or eligible new excerpts if background sending is separately enabled / 预览过的正文片段，单独允许后台发送后还会包含符合条件的新片段 |
| Reflect / 自主反思 | Filtered group statistics and candidate rule changes / 筛选后的分组统计及备选策略 |
| Test connection / 测试连接 | A fictional example / 虚构样例 |

Filters can miss sensitive information. Keep cloud options off for confidential work. Removing the key prevents new authenticated requests and does not recall previously submitted content. Avoid posting personal screenshots, indexes or logs in public issues.

敏感信息过滤可能漏检。处理保密资料时请关闭云端功能。移除密钥可以阻止后续认证请求，无法撤回已发送的内容。请勿在公开问题中附上个人截图、索引或日志。

## Update checks · 版本检查

The distributed build checks GitHub for a signed update feed once a day while running. Requests expose normal connection metadata such as IP address and the app user agent. File contents and search history are not included. Right-click the menu bar icon and choose 软件更新 to turn checks off. This is independent of DeepSeek.

发布版运行时默认每天向 GitHub 检查一次签名更新清单。请求包含 IP 地址、应用客户端标识等常规连接信息，不附带文件内容或搜索历史。可在菜单栏右键菜单的「软件更新」中关闭，与 DeepSeek 设置相互独立。
