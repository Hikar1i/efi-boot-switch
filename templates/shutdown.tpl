#!/bin/bash
# EFI Boot Switch - shutdown wrapper
# 替换系统 shutdown 命令，确保关机后下次开机默认回到当前系统
# 安装位置：/usr/local/bin/shutdown -> 此文件（通过 symlink）

UBUNTU_BOOT="__UBUNTU_BOOT__"
FLAG_FILE="/tmp/skip_bootnext"

if [ -f "$FLAG_FILE" ]; then
    echo "[INFO] Skip BootNext override (manual switch detected)"
    rm -f "$FLAG_FILE"
else
    echo "[INFO] Shutdown -> Next boot BootNext=$UBUNTU_BOOT"
    sudo /usr/bin/efibootmgr -n "$UBUNTU_BOOT"

    if [ $? -ne 0 ]; then
        echo "[ERROR] efibootmgr failed!"
    else
        sudo /usr/bin/efibootmgr | grep BootNext
    fi
fi

/sbin/shutdown "$@"
