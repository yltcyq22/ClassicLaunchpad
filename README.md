<div align="center">
  <img src="Docs/Icon.png" width="112" height="112" alt="ClassicLaunchpad">
  <h1>ClassicLaunchpad · 启动台</h1>
  <p>在 macOS 26 及更高版本上，像以前一样全屏浏览、搜索和整理应用。<br>
  Browse, search, and organize your apps in a familiar full-screen grid on macOS 26 and later.</p>
  <p><a href="https://github.com/yltcyq22/ClassicLaunchpad/releases/latest"><strong>下载 DMG · Download for Apple silicon</strong></a> &nbsp; · &nbsp; <a href="LICENSE">非商用许可 · Noncommercial license</a></p>
</div>

ClassicLaunchpad 是一款用 Swift 和 AppKit 编写的独立启动器。点一下就能打开应用，从图标上直接横拖也能翻页。想整理桌面时，长按拿起图标，把它放到另一个应用上，松手后两枚图标会一起缩进玻璃文件夹。

ClassicLaunchpad is an independent launcher built with Swift and AppKit. Click an app to open it, or drag sideways to turn the page, even when you start on an icon. To make a folder, hold an app, drag it over another, and release. Both icons settle into a glass folder that stays closed until you click it.

## 安装 · Installation

**Apple 芯片 Mac · macOS 26+ · Apple silicon only**<br>
界面和菜单主要使用简体中文。The interface and menus are primarily in Simplified Chinese.

| 中文 | English |
| --- | --- |
| 1. 从 [Releases](https://github.com/yltcyq22/ClassicLaunchpad/releases/latest) 下载并打开 `.dmg`。 | 1. Download and open the `.dmg` from [Releases](https://github.com/yltcyq22/ClassicLaunchpad/releases/latest). |
| 2. 沿箭头把左边的「启动台」拖到右边的「应用程序」文件夹。 | 2. Drag **启动台** on the left into **Applications** on the right. |
| 3. 弹出磁盘映像，从「应用程序」打开启动台。需要时可手动拖入 Dock。 | 3. Eject the disk image and open **启动台** from Applications. Drag it to the Dock if you want a shortcut. |

安装会保留系统的「App」和原有的 Dock 快捷方式。发行版使用本地临时签名，未经 Apple 公证。macOS 可能阻止首次打开。请先核对下载来源和校验值，参阅 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)，也可自行编译。

Installation leaves the built-in Apps launcher and your Dock shortcuts in place. The release is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Check the download source and checksum, then consult [Apple’s guidance](https://support.apple.com/en-us/102445) or build from source.

## 首次启动时的图标 · First-launch icon

安装窗口和下载包使用项目自己的九宫格图标。把「启动台」拖到系统或个人的「应用程序」文件夹，打开一次，再拖到 Dock。首次启动时，启动台从这台 Mac 的系统「App」读取图标，并在有写入权限时通过访达保存为启动台的自定义图标。整个过程在本机完成。找不到系统应用时会保留备用图标，已有的自定义图标也会保留。

The DMG uses the project's own grid icon. Drag **启动台** into `/Applications` or `~/Applications`, open it once, then pin it to the Dock. On first launch, the app reads the built-in Apps icon from your Mac. If the installation is writable, Finder saves it as a custom icon. This happens locally. Existing custom icons are preserved, and the bundled grid remains available if the system app is missing.

如需恢复九宫格，在访达里选中已安装的启动台，按 ⌘I，选中左上角的小图标后按 Delete。若 Dock 还显示旧图标，可移除该快捷方式后重新拖入。系统可能对自定义图标的高光和颜色做细微调整。

To restore the grid for this installation, select the app in Finder, press ⌘I, select the small icon at the top left and press Delete. If the Dock still shows a cached icon, remove the shortcut and pin the app again. The system may render custom icons with slightly different highlights or colors.

**校验 · Verification**<br>
下载包未包含 Apple 的图标文件。首次启动前可对应用执行严格签名校验。访达保存自定义图标后会添加文件属性，严格模式可能报告 Finder 信息或资源分支，已签名的 `Contents` 内容保持原样。<br>
No Apple icon files are included in the download. Perform strict signature checks before first launch. Finder adds metadata when it saves the custom icon, so strict verification may report Finder information or a resource fork afterward. The signed `Contents` directory is unchanged. [Apple QA1940](https://developer.apple.com/library/archive/qa/qa1940/_index.html)

## 操作 · Controls

| 操作 | 中文 | English |
| --- | --- | --- |
| 打开 · Launch | 单击打开，按住 ⌘ 单击可在访达中显示。 | Click to launch. Command-click to reveal in Finder. |
| 翻页 · Page | 在图标或空白处横拖，或用触控板双指轻扫。 | Drag sideways anywhere on the grid, or swipe with two fingers on a trackpad. |
| 搜索 · Search | 直接输入应用名、拼音或首字母，按回车打开。 | Type an app name, pinyin, or initials. Press Return to open a result. |
| 排列 · Arrange | 长按约 0.43 秒后拖到空隙，移至屏幕边缘稍停即可跨页。 | Hold for about 0.43 seconds and drag to a gap. Pause at an edge to move between pages. |
| 文件夹 · Folders | 拖到另一个图标上松手成组。点开后可改名，拖出面板即可移出。 | Drop onto another icon to group apps. Open the folder to rename it, or drag an app outside to remove it. |
| 撤销 · Undo | 按 ⌘Z 撤销最近的整理操作。按 Esc 取消拖动或返回。 | Press ⌘Z to undo a layout change. Press Esc to cancel a drag or go back. |

## 壁纸和隐私 · Wallpaper and privacy

布局保存在本机的 `~/Library/Application Support/local.cyq.ClassicLaunchpad/layout.json`。常规启动和玻璃效果无需录屏权限。如需尝试同步动态壁纸，在空白处点右键，选择「授权实时壁纸…」。授权后，只在启动台显示期间尝试读取独立的系统壁纸窗口，画面在本机模糊处理。无法取得该窗口时使用壁纸快照或缩略图。

The layout is saved locally at the path above. Launching apps and rendering glass require no screen recording permission. For optional live wallpaper, right-click an empty area and choose **授权实时壁纸…**. While the launcher is visible, it tries to capture only the system wallpaper window and blurs the frames locally. If unavailable, it uses a wallpaper snapshot or thumbnail. It does not record audio, save captured frames, or upload them.

## 构建 · Build

使用带 macOS 27 SDK 的 Xcode 命令行工具在 Apple 芯片 Mac 上编译。构建目标为 macOS 26，输出到 `build/启动台.app`。<br>
Build on an Apple silicon Mac with the Xcode Command Line Tools and the macOS 27 SDK. The app targets macOS 26 and is written to `build/启动台.app`.

```sh
./build.sh
```

打包 DMG 需要 Python 3 和 dmgbuild。打包脚本也会生成 SHA-256 校验文件。<br>
To build the DMG and its SHA-256 checksum, install dmgbuild in a Python 3 virtual environment.

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install dmgbuild==1.6.5
./Packaging/make-dmg.sh
```

下列检查使用临时布局和本机应用列表。生成的截图可能包含本机的应用名称，请勿随源码提交。<br>
The following checks use a temporary layout and your local app catalog. Screenshots under `snapshots/` may show your installed apps. Keep them out of commits.

```sh
TEST_BUILD=1 ./build.sh build/Checks.app
build/Checks.app/Contents/MacOS/ClassicLaunchpad --checks
```

## 许可 · License

本项目按 [PolyForm Noncommercial 1.0.0](LICENSE) 公开源码。许可允许非商用使用、修改和再分发，分发时请保留许可及所需声明。商业用途需要另行授权。

Source is available under [PolyForm Noncommercial 1.0.0](LICENSE). You may use, modify, and redistribute the project for noncommercial purposes under its terms. Include the license and required notices when redistributing. Commercial use requires separate permission.

本项目独立开发，与 Apple 无隶属关系。Apple、Mac 和 macOS 是 Apple Inc. 的商标。<br>
This is an independent project, unaffiliated with Apple. Apple, Mac, and macOS are trademarks of Apple Inc.
