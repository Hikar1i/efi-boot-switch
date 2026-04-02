#!/bin/bash
# EFI Boot Switch - 切换到 Windows 脚本
# 用法：switch-to-windows.sh [reboot|shutdown|set]
#   reboot   - 设置 BootNext 后立即重启（默认）
#   shutdown - 设置 BootNext 后立即关机
#   set      - 仅设置 BootNext，不重启/关机

TARGET="__WINDOWS_BOOT__"
TARGET_NAME="Windows"

MODE=${1:-reboot}

echo "======================================"
echo "EFI Boot Switch Tool"
echo "Target : $TARGET_NAME (Boot$TARGET)"
echo "Mode   : $MODE"
echo "======================================"

echo
echo "Setting BootNext -> Boot$TARGET ($TARGET_NAME)"

sudo /usr/bin/efibootmgr -n "$TARGET"

if [ $? -ne 0 ]; then
    echo "ERROR: Failed to set BootNext"
    exit 1
fi

# 写入标志文件，通知 reboot/shutdown 包装脚本和 systemd 钩子跳过 Ubuntu BootNext 覆盖
touch /tmp/skip_bootnext

echo
echo "BootNext successfully set."
echo
sudo /usr/bin/efibootmgr | grep BootNext
echo
echo "======================================"

case "$MODE" in
    reboot)
        echo "Rebooting now..."
        sleep 2
        sudo /sbin/reboot
        ;;
    shutdown)
        echo "Shutting down..."
        sleep 2
        sudo /sbin/shutdown now
        ;;
    set)
        echo "BootNext configured only. No reboot."
        ;;
    *)
        echo "Unknown mode: $MODE"
        echo "Usage: switch-to-windows.sh [reboot|shutdown|set]"
        exit 1
        ;;
esac
