# Network Monitor

[中文](README.md) | [English](README_EN.md)

Network Monitor 是一个轻量级 macOS 菜单栏监控工具，可实时显示网络上下行速率、CPU 使用率和内存使用率。应用只驻留在菜单栏，不显示 Dock 图标。

## 功能

- 在菜单栏实时显示上传和下载速率
- 显示 CPU 与内存使用率
- 使用紧凑的双行定宽布局，减少数值变化造成的抖动
- 支持 `0.5`、`1`、`2` 或 `5` 秒刷新间隔
- 可分别显示或隐藏网络、CPU、内存指标
- 可显示或隐藏菜单栏 logo
- 支持登录时自动启动
- 在下拉菜单中显示详细指标和活跃网络接口数量
- 聚合所有已启用、正在运行且非回环的网络接口
- 不依赖第三方运行时或外部服务

> 风扇区域目前仅显示“系统自动”。当前版本不读取或调节风扇转速。

## 系统要求

### 直接使用

- macOS 13 Ventura 或更高版本

### 从源码构建

- macOS 13 Ventura 或更高版本
- Xcode 或包含 Swift 编译器的 Xcode Command Line Tools

## 安装

### 从 GitHub Release 安装

1. 打开项目的 **Releases** 页面。
2. 下载 `Network-Monitor-vX.Y.Z-macOS.zip`。
3. 解压后将 `Network Monitor.app` 移到 `/Applications`。
4. 在“应用程序”中打开 `Network Monitor.app`。

当前公开构建采用 ad-hoc 签名，尚未经过 Apple 公证。若 macOS 阻止首次启动：

1. 在 Finder 中右键点击 `Network Monitor.app`，选择“打开”。
2. 如果仍被阻止，前往“系统设置 -> 隐私与安全性”，允许打开 Network Monitor。

### 从源码构建

```bash
git clone https://github.com/s65b40/network-monitor.git
cd network-monitor
./scripts/build_app.sh
open "Network Monitor.app"
```

构建结果位于项目根目录的 `Network Monitor.app`。构建脚本会针对当前 Mac 的处理器架构生成应用，并进行 ad-hoc 签名。

## 使用方法

### 查看实时状态

启动后，Network Monitor 不会显示主窗口或 Dock 图标。请在 macOS 菜单栏中查看：

- `↑`：当前上传速率
- `↓`：当前下载速率
- `CPU`：当前 CPU 使用率
- `MEM`：当前内存使用率

点击菜单栏区域可查看更详细的信息：

- 上行和下行速率
- CPU 使用率
- 已用内存、总内存和使用百分比
- 活跃网络接口数量
- 风扇占位状态

第一次启动时，速率可能短暂显示为 `0 B/s`，应用取得前后两次采样后会开始计算实时速率。

### 修改设置

点击菜单栏中的 Network Monitor，然后选择“设置...”：

- **刷新间隔**：选择 `0.5 秒`、`1 秒`、`2 秒` 或 `5 秒`
- **状态栏显示 logo**：显示或隐藏应用图标
- **状态栏指标**：分别控制网络速率、CPU 和内存的显示
- **登录时自动启动**：登录 macOS 后自动运行

设置会自动保存并立即生效。网络、CPU、内存至少需要保留一个状态栏指标。

### 设置登录时自动启动

建议先将应用移动到 `/Applications`，并从完整的 `Network Monitor.app` 启动。然后：

1. 打开“设置...”。
2. 勾选“登录时自动启动”。
3. 如果状态显示需要批准，前往“系统设置 -> 通用 -> 登录项”，允许 Network Monitor。

直接运行 `.build/release/NetworkMonitor` 仅适合调试，无法可靠测试登录项注册。

### 退出

点击菜单栏中的 Network Monitor，选择“退出 Network Monitor”。

## 指标说明

- **网络速率**：读取 macOS 本地网络接口字节计数，聚合活跃的非回环接口后计算每秒变化量。
- **CPU 使用率**：根据 macOS 各处理器 tick 计数计算。
- **内存使用率**：根据本机物理内存和 VM 统计数据计算。
- **活跃接口**：当前已启用、正在运行且非回环的接口数量。

多个网络接口同时工作时，显示值是它们的合计速率，不代表单个 Wi-Fi 或以太网接口。

## 项目结构

```text
.
├── .github/
│   ├── ISSUE_TEMPLATE/          # Issue 模板
│   └── workflows/build.yml      # 构建与 Release 自动化
├── Resources/
│   ├── AppIcon.icns             # 应用图标
│   └── Info.plist               # 应用元数据与版本
├── Sources/NetworkMonitor/
│   └── main.swift               # AppKit 应用源码
├── docs/
│   ├── RELEASE.md               # 发布流程
│   └── release-notes/           # 各版本发布说明
├── scripts/
│   ├── build_app.sh             # 构建 .app
│   ├── generate_icon.swift      # 图标生成源码
│   └── package_release.sh       # 生成发布 zip
├── CHANGELOG.md
├── LICENSE
└── Package.swift
```

`.build/`、`dist/` 和 `Network Monitor.app/` 是本地生成目录，不提交到 Git。

## 打包与发布

生成发布压缩包：

```bash
./scripts/package_release.sh
```

输出示例：

```text
dist/Network-Monitor-v0.1.0-macOS.zip
```

推送与 `Resources/Info.plist` 中版本一致的 `v*` 标签后，GitHub Actions 会验证版本、构建应用并创建 GitHub Release：

```bash
git tag v0.1.0
git push origin v0.1.0
```

详细步骤见 [docs/RELEASE.md](docs/RELEASE.md)。

## 隐私

Network Monitor 不会上传网络流量、系统指标或其他数据。所有指标均通过 macOS 本地系统 API 读取并在设备上计算。应用不分析数据包内容。

## 已知限制

- 当前界面为中文。
- 当前版本不读取或控制风扇转速。
- 默认发布构建采用 ad-hoc 签名，未进行 Developer ID 签名和 Apple 公证。
- 网络速率是所有活跃非回环接口的聚合值。

## 致谢

本工具在 OpenAI Codex 的帮助下开发完成。

## 许可证

本项目采用 [MIT License](LICENSE)。
