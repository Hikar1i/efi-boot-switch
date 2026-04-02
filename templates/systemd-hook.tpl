#!/bin/bash
# EFI Boot Switch - systemd 关机钩子
# 安装位置：/lib/systemd/system-shutdown/set-ubuntu-bootnext.shutdown
#
# systemd 在真正关机/重启前会执行此目录下所有可执行文件
# 无论触发来源是 GUI 按钮、命令行还是远程 ssh，均会执行
# 此钩子确保每次关机/重启后下次仍进入 Ubuntu
#
# 例外：switch-to-windows.sh 会写入 /tmp/skip_bootnext 来跳过本钩子

UBUNTU_BOOT="__UBUNTU_BOOT__"
FLAG_FILE="/tmp/skip_bootnext"

if [ -f "$FLAG_FILE" ]; then
    echo "[boot-switch] skip_bootnext flag detected, skipping BootNext override." | systemd-cat -t boot-switch
    rm -f "$FLAG_FILE"
else
    echo "[boot-switch] Setting BootNext -> Boot$UBUNTU_BOOT (Ubuntu)" | systemd-cat -t boot-switch
    /usr/bin/efibootmgr -n "$UBUNTU_BOOT"
fi
