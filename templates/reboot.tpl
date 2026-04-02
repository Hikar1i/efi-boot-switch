#!/bin/bash
# EFI Boot Switch - reboot wrapper
# 替换系统 reboot 命令，确保重启后默认回到当前系统
# 安装位置：/usr/local/bin/reboot -> 此文件（通过 symlink）

UBUNTU_BOOT="__UBUNTU_BOOT__"
FLAG_FILE="/tmp/skip_bootnext"

if [ -f "$FLAG_FILE" ]; then
    echo "[INFO] Skip BootNext override (manual switch detected)"
    rm -f "$FLAG_FILE"
else
    echo "[INFO] Default reboot -> BootNext=$UBUNTU_BOOT"
    sudo /usr/bin/efibootmgr -n "$UBUNTU_BOOT"

    if [ $? -ne 0 ]; then
        echo "[ERROR] efibootmgr failed!"
    else
        sudo /usr/bin/efibootmgr | grep BootNext
    fi
fi

/sbin/reboot "$@"
