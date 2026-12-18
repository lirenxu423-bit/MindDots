# Updating MindDots · 软件更新

The public distribution checks [the latest release feed](https://github.com/lirenxu423-bit/MindDots/releases/latest/download/appcast.xml) daily. Right-click the menu bar folder to check now or change your preferences. Automatic installation is off by default. Run the app from a writable Applications folder, outside the DMG.

公开发行版每天检查最新正式版。右键点菜单栏的文件夹可立即检查或更改偏好。默认安装前询问。请先将应用从磁盘映像拖到可写的应用程序目录，再运行。

[Sparkle](https://sparkle-project.org/documentation/) verifies an Ed25519 signature on the feed, requires the expected bundle identifier and verifies the ZIP before extraction. This authenticates updates relative to an installed copy. It does not establish trust in the first download or replace Apple notarization.

更新组件会校验清单签名、应用标识，以及解压前的 ZIP 签名。它依赖已安装应用内的公钥，无法替代首次下载时的 Apple 开发者签名和公证。

## MindMyFiles → MindDots (9.7)

Keep the old GitHub repository name reserved for redirects. Never create another repository at that path. Older releases request [the original feed](https://github.com/lirenxu423-bit/MindMyFiles/releases/latest/download/appcast.xml). Check that it and the new feed return identical signed bytes after each release. Keep the app identifier, Ed25519 key, preferences domain and Keychain service stable. Sparkle can keep the previous bundle filename on disk when updating an existing installation.

旧版仍通过原地址检查更新，请勿重复使用旧仓库名。升级后磁盘上的应用文件名可能仍为 MindMyFiles.app。可在「关于 MindDots」中核对版本，无需另装一份或搬迁资料。

## Release checklist for maintainers

1. Increment both version fields in `Resources/Info.plist`. Keep the bundle identifier and signing key stable. Run `bash build.sh test`, then `bash build.sh release`. Only release builds fetch the pinned Sparkle archive. The plain build and test builds do not contact the release feed.
2. Release builds use an ad-hoc signature. For notarized distribution, sign all nested components and the app with Developer ID and the hardened runtime, notarize and staple the app before packaging. Follow [Apple's distribution guidance](https://developer.apple.com/developer-id/).
3. Run `bash scripts/package.sh` on the maintainer Mac. The Sparkle signing key must already be in the local Keychain under the app-specific account. Never commit or publish it. Keep an encrypted backup. Forks should replace the feed, repository URL, bundle ID and public key with their own before distribution.
4. Run `swift scripts/verify-update.swift build/MindDots.app build/dist` and `(cd build/dist && shasum -a 256 -c SHA256SUMS.txt)`. Test installation and an upgrade using a disposable copy. Check that the DMG contains an Applications shortcut and the same signed app as the ZIP.
5. Stage the matching DMG, ZIP, appcast.xml and SHA256SUMS.txt together in a draft GitHub Release with tag `v<short version>`. Publish as the latest release only after checking all four files. Keep the versioned ZIP and feed intact. Verify the live latest URL, archive and checksums. To correct a published build, ship a higher build number.
