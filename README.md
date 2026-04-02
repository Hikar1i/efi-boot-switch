# EFI Boot Switch

在 Ubuntu + Windows 双系统环境下，确保每次关机或重启后**自动回到 Ubuntu**，只有手动执行切换命令时才进入 Windows。

适用于需要远程管理的 Ubuntu 主机（无法在开机时手动选择系统）。

## 工作原理

工具通过三层机制确保系统稳定回到 Ubuntu：

| 层级 | 机制 | 覆盖场景 |
|------|------|----------|
| 第一层 | 替换 `reboot` / `shutdown` 命令 | 命令行关机/重启 |
| 第二层 | systemd 关机钩子 | GUI 按钮、任意触发源 |
| 切换机制 | `/tmp/skip_bootnext` 标志文件 | 主动切换到 Windows 时跳过上述两层 |

## 快速安装

```bash
git clone https://github.com/YOUR_USERNAME/switch-system.git
cd switch-system/src
bash install.sh
```

安装脚本会引导你完成所有步骤，无需提前手动配置。

## 安装流程说明

`install.sh` 会依次：

1. 检查 `efibootmgr` 依赖
2. 展示当前所有 EFI 引导条目
3. **自动识别**当前 Ubuntu 的 EFI 编号（基于 `BootCurrent`），可手动覆盖
4. **自动识别** Windows Boot Manager 的 EFI 编号，可手动覆盖
5. 展示安装摘要，确认后执行：
   - 从模板生成脚本（填入你选择的 EFI 编号）
   - 安装 systemd 关机钩子（需要 sudo）
   - 创建 `/usr/local/bin/` 下的命令链接（需要 sudo）
   - 可选：配置 `sudo` 免密码（推荐远程服务器场景）
   - 可选：在桌面创建「Switch To Windows」快捷方式

## 安装后的文件清单

| 文件/链接 | 说明 |
|-----------|------|
| `src/switch-to-windows.sh` | 切换到 Windows 的脚本 |
| `src/switch-to-ubuntu.sh` | 从 Windows 切回 Ubuntu 的脚本 |
| `src/reboot` | 重启包装脚本（自动设 Ubuntu BootNext）|
| `src/shutdown` | 关机包装脚本（自动设 Ubuntu BootNext）|
| `/lib/systemd/system-shutdown/set-ubuntu-bootnext.shutdown` | systemd 关机钩子 |
| `/usr/local/bin/switchwin` | → `src/switch-to-windows.sh` |
| `/usr/local/bin/switchubuntu` | → `src/switch-to-ubuntu.sh` |
| `/usr/local/bin/reboot` | → `src/reboot`（包装脚本）|
| `/usr/local/bin/shutdown` | → `src/shutdown`（包装脚本）|
| `~/Desktop/Switch_to_Windows.desktop` | 桌面快捷方式（可选）|

## 使用说明

### 切换到 Windows

```bash
switchwin              # 设置下次进 Windows，立即重启
switchwin shutdown     # 设置下次进 Windows，立即关机
switchwin set          # 仅设置 BootNext，不重启（下次重启时生效）
```

### 切换回 Ubuntu（从 Windows 侧操作）

```bash
switchubuntu           # 设置下次进 Ubuntu，立即重启
switchubuntu set       # 仅设置 BootNext，不重启
```

### 日常关机/重启（保持 Ubuntu）

直接使用 GUI 按钮，或命令行：

```bash
reboot
shutdown now
shutdown -h now
```

这些操作均会自动确保下次进入 Ubuntu。

## 还原

```bash
bash uninstall.sh
```

还原脚本会删除 symlink 和 systemd 钩子，恢复系统原生状态。项目目录下的脚本文件不会被删除。

## 注意事项

### sudo 免密码配置

脚本中的 `efibootmgr` 需要 root 权限。install.sh 提供可选的免密码配置，写入 `/etc/sudoers.d/efi-boot-switch`：

```
chen1 ALL=(ALL) NOPASSWD: /usr/bin/efibootmgr
chen1 ALL=(ALL) NOPASSWD: /sbin/reboot
chen1 ALL=(ALL) NOPASSWD: /sbin/shutdown
```

如果不配置，在终端执行切换命令时会提示输入 sudo 密码；桌面快捷方式场景下**强烈建议配置**，否则图形界面无法弹出密码输入框。

### BootCurrent 说明

`BootCurrent` 是 UEFI 固件记录的"本次从哪个条目启动"的值，是识别当前系统 EFI 编号最可靠的方式，比匹配名称更准确。

### 桌面快捷方式

安装时选择添加桌面图标后，桌面会出现「Switch To Windows」图标，点击即可在终端中执行 `switchwin` 切换系统。

首次点击若系统提示「不信任」，请右键图标 → **允许运行**。

> 桌面图标需要配置 sudo 免密码才能正常工作，否则点击后终端无法获取 sudo 权限。
