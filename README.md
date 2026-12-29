# OhMyClipboard

一款原生 macOS 剪贴板工具。按 **⌃⌘V** 找回之前复制的文字和截图，点一下就能取用。点图钉把常用内容固定在顶部，点书签收藏到九宫格。

A native macOS clipboard manager with local history, screenshot markup and pinned favorites. Built with SwiftUI and AppKit. The interface is in Simplified Chinese.

<p align="center">
  <img src="docs/images/film.png" width="680" alt="清透玻璃胶片视图，同时显示海岸列车、雪山初照、金色山丘和林间瀑布。每张图片下方有图钉、书签和更多操作">
</p>

## 构建与试用

应用可在 macOS 26 及以上版本运行。编译需要带 macOS 27.3 或更新 SDK 的 Xcode，签名需要 Apple Development 身份。不依赖第三方 Swift 包。

```bash
git clone https://github.com/Shallow-dusty/oh-my-clipboard.git
cd oh-my-clipboard
./build.sh
open build/OhMyClipboard.app --args --preview
```

示例模式使用内存中的虚构数据。点选只显示反馈，不监听或写入系统剪贴板。退出示例后正常打开，选择「开始记录」或「仅查看收藏」。如需安装，将构建产物移动到自己的「应用程序」目录。升级前请先退出旧版。

构建脚本会选择钥匙串中唯一有效的 Apple Development 身份。如果有多张证书，通过 `SIGN_IDENTITY` 提供公开指纹。请勿提交证书、密钥或个人配置。没有开发证书时可直接运行下文的源码自检。

## 常用操作

<p align="center">
  <img src="docs/images/history.png" width="46%" alt="浅色列表，已固定的图钉为橙色，已收藏的书签为系统强调色">
  <img src="docs/images/clear.png" width="46%" alt="清透玻璃列表，右侧依次是图钉、书签和更多操作">
</p>

**点内容取用，点图标管理。** 图钉和书签可以同时启用。点「…」能命名、分组、分配快捷位或删除，右键也能打开菜单。取消带分组、别名或快捷位的收藏前会要求确认。

| 动作 | 用法 |
|---|---|
| 呼出与收起 | ⌃⌘V。按 Esc 逐层关闭预览、编辑和面板 |
| 移动面板 | 拖动顶部短横条。面板记住显示器和位置，重启后沿用。选项菜单里可「恢复跟随鼠标」 |
| 找回内容 | 搜索文字、来源或分组。方向键选择，回车或单击取用，⌥ 点击只复制 |
| 切换视图 | ⌘L 列表、⌘R 胶片、⌘G 收藏夹。⌘1–9 快速取用 |
| 固定和收藏 | 点图钉或按 ⌘P 固定，点书签或按 ⌘D 收藏。再次操作即可取消 |
| 大图预览 | 玻璃主题下，悬停图片或按 ⌘Y，搜索为空时也能按空格 |
| 隐藏图标 | 关闭「在菜单栏显示」。再次打开应用即可进入设置 |

**清空历史** 只移除普通记录，固定、收藏和当前系统剪贴板保持不变。**清空收藏** 移除全部收藏标记、分组关系、别名和快捷位，保留固定，内容仍可在本次历史中取用。两个操作都要确认，范围包含当前筛选之外的记录。退出应用后只保留仍被固定或收藏的内容。

<p align="center">
  <img src="docs/images/favorites.png" width="546" alt="九宫格收藏夹，支持固定、取消收藏和快捷位">
</p>

## 玻璃主题

在设置中可选标准玻璃和清透玻璃。右上角分段控件可单击，也可按住左右滑动。松开后才切换视图，移到控件外松开则取消。工具按钮可轻拉，移出按钮再松手不会执行操作。右下角的操作按钮取用当前选中项，按住 ⌥ 时只复制。减弱动态效果时，拖动选择仍可用。

### 紧凑胶片

玻璃主题下按 ⌘R 切到 560 × 250 pt 的胶片条。每屏能完整看到四张 120 × 86 pt 的预览，图片按原比例缩放。悬停时当前卡片原地放大，邻近卡片不移动。打开「减少动态效果」时保留选中边框，不缩放。

左右方向键切换条目。搜索框为空时按空格打开或关闭完整预览，输入搜索词后使用 ⌘Y。大图会根据屏幕余量避开胶片条。单击取用，⌥ 单击只复制。

<p align="center">
  <img src="docs/images/film-light.png" width="560" alt="浅色胶片视图中的四张风景照片">
</p>

## 截图与标注

<img align="right" src="docs/images/stack.png" width="176" alt="截屏叠放缩略图与更多操作">

按 ⌃⇧⌘4 复制选区，或在系统截屏工具中将存储位置设为剪贴板。缩略图浮在右下角，5 秒后收起，悬停时暂停。连续截屏最多叠放 5 张。悬停后点缩略图右下角的「…」可切换截图、另存为、固定或收藏。单击预览后可使用画笔、箭头、矩形、实心遮盖和撤销。拖到访达可导出 PNG。

浮窗依据 PNG 的 EXIF `UserComment = Screenshot` 识别截屏。其他工具可能移除标记，重新复制带标记的图片也可能触发浮窗。设置里可单独关闭「显示截图浮窗」。使用应用内区域截屏时，macOS 可能询问录屏权限。

<br clear="right">

## 自动粘贴与隐私

- 默认只复制。可从菜单栏开启「单击自动粘贴」。应用检查原进程、窗口和剪贴板版本，条件满足时发送粘贴键，不自动提交。macOS 27.3 起可按[目标应用限制控制范围](https://support.apple.com/en-us/149699)。没有控制权限也能使用历史和手动粘贴。
- 使用 Ghostty 和 Pi 时可启用针对 Pi 的图片 ⌃V。通过前台窗口的默认 Pi 标题识别，自定义标题、分屏或终端复用器可能导致识别偏差。常见终端的多行文本只复制。
- 开始记录后约每 0.2 秒检查一次变化，快速连续复制可能遗漏。普通历史仅在内存，最多 100 条、约 72 MiB。文字限 512 KiB，图片转 PNG 后限 12 MiB。
- 固定和收藏合计最多 256 MiB，保存在 `~/Library/Application Support/QuickPaste-Glass/favorites.plist`，文件权限为 0600，**没有加密**。为兼容既有用户，存储目录和应用标识保留旧名称。
- 应用不上传内容、不添加登录项。过滤部分密码管理器以及标记为敏感或临时的条目。普通文字里的密钥仍有可能进入历史，复制前可暂停。系统 Spotlight 的剪贴板历史独立管理。

## 验证

在已登录的 macOS 图形会话里运行。自检使用合成内容、独立命名的测试剪贴板和临时存储。测试不会自动向其他应用发送按键。

```bash
./check.sh --source-only           # 直接从源码编译测试，不需要开发证书
./check.sh --timed-thumbnail-test  # 先运行 ./build.sh，再测试签名包及浮窗计时
```

可选的 Pi 测试使用 Node.js 24 与本机托管的 Pi 安装。执行主测试后运行 `node --experimental-test-module-mocks Checks/Pi.mjs`。README 中的界面由原生应用在合成数据上渲染。[四张风景示例图](Resources/Samples) 由 OpenAI 图像生成工具生成，随应用提供，示例模式无需联网。

[MIT License](LICENSE)
