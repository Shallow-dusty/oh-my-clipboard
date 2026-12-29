# OhMyClipboard

一款原生 macOS 剪贴板工具。按 **⌃⌘V** 找回之前复制的文字和截图，点一下就能取用。把常用内容固定在顶部，或存入多个收藏分组。

A native macOS clipboard manager with local history, screenshot markup and pinned favorites. Built with SwiftUI and AppKit. The interface is in Simplified Chinese.

<p align="center">
  <img src="docs/images/history.png" width="440" alt="玻璃主题的剪贴板历史，顶部可拖动，右侧可清空历史">
</p>

## 构建与试用

需要 macOS 26 及以上版本、Xcode 26 或更新的工具链，以及可用的 Apple Development 签名身份。不依赖第三方 Swift 包。

```bash
git clone https://github.com/Shallow-dusty/oh-my-clipboard.git
cd oh-my-clipboard
./build.sh
open build/OhMyClipboard.app --args --preview
```

示例模式使用内存中的虚构数据。点选只显示反馈，不监听或写入系统剪贴板。退出示例后正常打开，选择「开始记录」或「仅查看收藏」。如需安装，将构建产物移动到自己的「应用程序」目录。升级前请先退出旧版。

构建脚本会选择钥匙串中唯一有效的 Apple Development 身份。如果有多张证书，通过 `SIGN_IDENTITY` 提供公开指纹。请勿提交证书、密钥或个人配置。没有开发证书时可直接运行下文的源码自检。

## 常用操作

| 动作 | 用法 |
|---|---|
| 呼出与收起 | ⌃⌘V。按 Esc 逐层关闭预览、编辑和面板 |
| 移动面板 | 拖动顶部短横条。面板记住显示器和位置，重启后沿用。选项菜单里可「恢复跟随鼠标」 |
| 找回内容 | 搜索文字、来源或分组。方向键选择，回车或单击取用，⌥ 点击只复制 |
| 切换视图 | ⌘L 列表、⌘R 胶片、⌘G 收藏夹。⌘1–9 快速取用 |
| 固定和收藏 | ⌘P 固定、⌘D 收藏。右键命名、加入分组或分配收藏快捷位 |
| 大图预览 | 玻璃主题下，悬停图片或按 ⌘Y，搜索为空时也能按空格 |
| 隐藏图标 | 关闭「在菜单栏显示」。再次打开应用即可进入设置 |

**清空历史** 只移除普通记录，固定、收藏和当前系统剪贴板保持不变。**清空收藏** 移除全部星标、分组关系、别名和快捷位，保留固定，内容仍可在本次历史中取用。两个操作都要确认，范围包含当前筛选之外的记录。退出应用后只保留仍被固定或收藏的内容。

## 截图与标注

按 ⌃⇧⌘4 复制选区，或在系统截屏工具中将存储位置设为剪贴板。缩略图浮在右下角，5 秒后收起，悬停时暂停。连续截屏最多叠放 5 张，点数量可切换。单击预览后可使用画笔、箭头、矩形、实心遮盖和撤销。拖到访达可导出 PNG。

浮窗依据 PNG 的 EXIF `UserComment = Screenshot` 识别截屏。其他工具可能移除标记，重新复制带标记的图片也可能触发浮窗。设置里可单独关闭「显示截图浮窗」。使用应用内区域截屏时，macOS 可能询问录屏权限。

<p align="center">
  <img src="docs/images/favorites.png" width="455" alt="九格收藏夹">
  <img src="docs/images/stack.png" width="176" alt="连续截屏的叠放缩略图">
</p>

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

可选的 Pi 测试使用 Node.js 24 与本机托管的 Pi 安装。执行主测试后运行 `node --experimental-test-module-mocks Checks/Pi.mjs`。界面示例图由自检在合成数据上生成。

[MIT License](LICENSE)
