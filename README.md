# DockClickHideTool

DockClickHideTool 是一个轻量的 macOS 菜单栏工具。它可以让你单击“当前前台应用自己的 Dock 图标”时，自动最小化该应用窗口，同时尽量不影响 Dock 原本的启动、切换和打开窗口行为。

## 功能特点

- 单击当前前台应用自己的 Dock 图标时，最小化该应用当前可最小化的窗口。
- 应用未启动时，保留 Dock 原生单击启动行为。
- 应用已启动但不在前台时，保留 Dock 原生单击切换行为。
- 当前前台应用没有标准焦点窗口时，不强行处理。
- 菜单栏常驻，不显示 Dock 图标。
- 菜单栏入口支持暂停/恢复、开启/关闭不息屏、显示控制窗口、开机自启动和退出。
- 不息屏使用 macOS 电源断言实现，退出应用时会自动释放。

## 系统要求

- macOS 13.0 或更高版本。
- Xcode Command Line Tools，用于本地编译 Swift 程序。
- “辅助功能”权限，用于识别 Dock 点击和最小化其他应用窗口。

如果尚未安装 Xcode Command Line Tools，请先执行：

```bash
xcode-select --install
```

## 依赖说明

本项目是原生 Swift/AppKit 工具，没有 Node.js、Python 或第三方包依赖，因此不需要 `package.json` 或 `requirements.txt`。

项目依赖的系统框架已在 `Package.swift` 和构建脚本中声明：

- `AppKit`
- `ApplicationServices`
- `IOKit`

## 一键安装

从 GitHub 拉取代码后，在项目根目录执行：

```bash
/bin/zsh Scripts/setup.sh
```

脚本会自动完成以下步骤：

- 检查是否在 macOS 上运行。
- 检查是否存在 Swift 编译器和 `codesign`。
- 构建 `.app`。
- 安装到 `~/Applications/DockClickHideTool.app`。
- 对应用做本地 ad-hoc 签名，减少辅助功能权限异常。
- 清理本工具旧的辅助功能授权记录，避免出现“开关已开启但实际无权限”的假状态。
- 启动应用。
- 打开“系统设置 -> 隐私与安全性 -> 辅助功能”，方便你授权。

授权时，请在辅助功能列表中打开 `DockClickHideTool` 的开关。如果它已经是开启状态，请先关闭再开启一次。授权后如果控制窗口仍提示缺少权限，请退出并重新打开一次应用。

## 可选配置

默认情况下不需要配置文件。若你想修改安装路径或安装行为，可以复制配置样例：

```bash
cp .env.example .env
```

可配置项：

- `APP_INSTALL_DIR`：应用安装目录，默认是 `$HOME/Applications`。
- `OPEN_AFTER_INSTALL`：安装后是否自动打开应用，默认是 `true`。
- `OPEN_ACCESSIBILITY_SETTINGS`：安装后是否打开辅助功能设置，默认是 `true`。
- `RESET_ACCESSIBILITY`：是否重置本工具旧的辅助功能授权，默认是 `true`。

普通用户建议保持默认配置。本地重新构建会改变 ad-hoc 签名哈希，重置旧授权可以避免 macOS 保留失效的蓝色开关。

## 手动构建

如果你不想使用一键安装脚本，也可以分步执行：

```bash
/bin/zsh Scripts/build-app.sh
/bin/zsh Scripts/install-app.sh
open ~/Applications/DockClickHideTool.app
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
```

构建产物位于：

```text
dist/DockClickHideTool.app
```

推荐始终运行安装后的固定路径：

```text
~/Applications/DockClickHideTool.app
```

这样可以减少 macOS 辅助功能权限绑定到错误副本的问题。

`Scripts/install-app.sh` 默认也会清理旧的辅助功能授权。如果你只是验证构建、不想影响当前授权，可以临时执行：

```bash
RESET_ACCESSIBILITY=false /bin/zsh Scripts/install-app.sh
```

## 基本使用

启动后，应用会显示一个控制窗口，并在菜单栏显示一个窗口收起样式的图标。

常用操作：

- 单击当前前台应用自己的 Dock 图标：最小化该应用窗口。
- 单击其他应用的 Dock 图标：保持 macOS 原生切换行为。
- 单击未启动应用的 Dock 图标：保持 macOS 原生启动行为。
- 点击菜单栏图标：打开菜单。
- 选择 `暂停收起`：临时停用 Dock 单击收起功能。
- 选择 `开启不息屏`：阻止显示器因空闲而关闭。
- 选择 `开启开机自启动`：下次登录时自动启动工具。
- 选择 `显示控制窗口`：重新打开控制窗口。
- 选择 `退出`：关闭工具并释放不息屏状态。

## 卸载方法

退出工具后执行：

```bash
pkill -f DockClickHideTool || true
rm -rf ~/Applications/DockClickHideTool.app
rm -f ~/Library/LaunchAgents/local.mactools.DockClickHideTool.fresh.plist
tccutil reset Accessibility local.mactools.DockClickHideTool.fresh
```

如果你修改过 `APP_INSTALL_DIR`，请把卸载命令中的 `~/Applications` 替换成你的实际安装目录。

## 常见问题

### 提示缺少“辅助功能”权限怎么办？

请打开“系统设置 -> 隐私与安全性 -> 辅助功能”，找到 `DockClickHideTool` 并开启开关。若已经开启但仍无效，先关闭再开启，然后退出并重新打开应用：

```bash
pkill -f DockClickHideTool
open ~/Applications/DockClickHideTool.app
```

### 辅助功能开关已打开但功能仍不生效怎么办？

这通常是 macOS 把权限绑定到了旧的 app 副本或旧签名。请执行：

```bash
pkill -f DockClickHideTool || true
tccutil reset Accessibility local.mactools.DockClickHideTool.fresh
open ~/Applications/DockClickHideTool.app
```

然后在辅助功能设置里重新开启 `DockClickHideTool`。

### 菜单栏看不到图标怎么办？

如果看不到菜单栏图标，请先确认应用正在运行：

```bash
pgrep -fl DockClickHideTool
```

如果进程存在但菜单栏仍看不到，可能是菜单栏空间不足，macOS 会隐藏部分状态栏项目。可以先退出一些菜单栏图标较多的应用，或通过控制窗口继续使用和退出本工具。

### 为什么没有 Dock 图标？

这是设计行为。DockClickHideTool 是菜单栏常驻工具，避免占用 Dock 空间。需要退出时，请点击菜单栏图标并选择 `退出`。

### 为什么某些应用不会被最小化？

工具依赖 macOS Accessibility API。少数应用的窗口不是标准窗口，或 Dock 标题和应用名不一致，工具会保持原生行为，不强行处理。

### 不息屏会一直占用系统设置吗？

不会。不息屏通过 macOS 电源断言实现，仅在工具运行且功能开启时生效。退出工具时会自动释放。

## 实现原理

工具通过以下流程尽量避免误触：

- 监听全局左键点击。
- 使用 Accessibility API 判断点击位置是否是 Dock 项。
- 判断 Dock 项标题是否匹配当前前台应用名。
- 判断当前前台应用是否存在未最小化的焦点窗口。
- 等 Dock 默认行为先执行，再延迟很短时间最小化窗口。

## 项目结构

```text
.
├── Package.swift
├── README.md
├── Resources/
│   └── Info.plist
├── Scripts/
│   ├── build-app.sh
│   ├── install-app.sh
│   └── setup.sh
└── Sources/
    └── DockClickHideTool/
        └── main.swift
```
