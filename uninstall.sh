#!/bin/bash
# =============================================================================
# EFI Boot Switch - 还原脚本
# 功能：卸载 install.sh 安装的所有组件，还原系统到原生状态
# 用法：bash uninstall.sh
# =============================================================================

set -e

# ── 颜色定义 ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# ── 常量 ──────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ICONS_DIR="$SCRIPT_DIR/.icons"
HOOK_DEST="/lib/systemd/system-shutdown/set-ubuntu-bootnext.shutdown"
SUDOERS_FILE="/etc/sudoers.d/efi-boot-switch"
DESKTOP_FILE_NAME="Switch_to_Windows.desktop"
SYMLINKS=(
    "/usr/local/bin/reboot"
    "/usr/local/bin/shutdown"
    "/usr/local/bin/switchwin"
    "/usr/local/bin/switchubuntu"
)

# ── 工具函数 ──────────────────────────────────────────────────────────────────
print_header() {
    echo
    echo -e "${BOLD}${YELLOW}══════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${YELLOW}   EFI Boot Switch - 还原程序${NC}"
    echo -e "${BOLD}${YELLOW}══════════════════════════════════════════════════${NC}"
    echo
}

print_step() {
    echo
    echo -e "${BOLD}${CYAN}▶ $1${NC}"
}

print_ok() {
    echo -e "  ${GREEN}✓${NC} $1"
}

print_warn() {
    echo -e "  ${YELLOW}⚠${NC} $1"
}

print_skip() {
    echo -e "  ${CYAN}-${NC} $1"
}

confirm() {
    local prompt="$1"
    local default="${2:-y}"
    local hint
    if [ "$default" = "y" ]; then
        hint="[Y/n]"
    else
        hint="[y/N]"
    fi
    while true; do
        read -rp "  $prompt $hint: " answer
        answer="${answer:-$default}"
        case "${answer,,}" in
            y|yes) return 0 ;;
            n|no)  return 1 ;;
            *) echo "  请输入 y 或 n" ;;
        esac
    done
}

require_sudo() {
    if ! sudo -n true 2>/dev/null; then
        echo
        echo -e "  ${YELLOW}以下操作需要 sudo 权限，请输入密码：${NC}"
        sudo true
    fi
}

# ── 扫描已安装的组件 ──────────────────────────────────────────────────────────
scan_installed() {
    print_step "检测已安装的组件"
    echo

    FOUND_SYMLINKS=()
    FOUND_OTHER_SYMLINKS=()
    for link in "${SYMLINKS[@]}"; do
        if [ -L "$link" ]; then
            local target
            target=$(readlink "$link")
            if [[ "$target" == "$SCRIPT_DIR"* ]]; then
                FOUND_SYMLINKS+=("$link")
                echo "    [已安装] $link -> $target"
            else
                FOUND_OTHER_SYMLINKS+=("$link")
                print_warn "$link 存在但指向不同目标（$target），将跳过"
            fi
        elif [ -e "$link" ]; then
            print_warn "$link 存在但不是 symlink，将跳过（不安全删除）"
        else
            print_skip "$link 未安装，跳过"
        fi
    done

    FOUND_HOOK=false
    if [ -f "$HOOK_DEST" ]; then
        FOUND_HOOK=true
        echo "    [已安装] $HOOK_DEST"
    else
        print_skip "$HOOK_DEST 未安装，跳过"
    fi

    FOUND_SUDOERS=false
    if [ -f "$SUDOERS_FILE" ]; then
        FOUND_SUDOERS=true
        echo "    [已安装] $SUDOERS_FILE"
    else
        print_skip "$SUDOERS_FILE 未安装，跳过"
    fi

    # 扫描桌面快捷方式
    FOUND_DESKTOP=""
    local desktop_dir
    if [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" ]; then
        # shellcheck source=/dev/null
        source "${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" 2>/dev/null || true
    fi
    desktop_dir="${XDG_DESKTOP_DIR:-$HOME/Desktop}"
    local candidate="$desktop_dir/$DESKTOP_FILE_NAME"

    if [ -f "$candidate" ]; then
        # 只处理图标路径指向本项目 .icons 目录的文件（避免误删用户自建的同名文件）
        if grep -q "$ICONS_DIR" "$candidate" 2>/dev/null; then
            FOUND_DESKTOP="$candidate"
            echo "    [已安装] $candidate"
        else
            print_warn "$candidate 存在但图标路径不匹配本项目，跳过"
        fi
    else
        print_skip "$candidate 未安装，跳过"
    fi
}

# ── 还原摘要 ──────────────────────────────────────────────────────────────────
show_summary() {
    print_step "还原摘要"
    echo
    echo "  将要删除以下组件："

    local anything_to_remove=false

    for link in "${FOUND_SYMLINKS[@]}"; do
        echo "    • 删除 symlink：$link"
        anything_to_remove=true
    done

    if $FOUND_HOOK; then
        echo "    • 删除 systemd 钩子：$HOOK_DEST"
        anything_to_remove=true
    fi

    if $FOUND_SUDOERS; then
        echo "    • 删除 sudoers 配置：$SUDOERS_FILE"
        anything_to_remove=true
    fi

    if [ -n "$FOUND_DESKTOP" ]; then
        echo "    • 删除桌面快捷方式：$FOUND_DESKTOP"
        anything_to_remove=true
    fi

    echo
    echo "  不会修改的内容："
    echo "    • $SCRIPT_DIR/ 下的脚本文件（保留，仅删除系统级安装的部分）"
    echo

    if ! $anything_to_remove; then
        echo -e "  ${GREEN}未检测到任何已安装的组件，无需还原${NC}"
        echo
        exit 0
    fi
}

# ── 执行还原 ──────────────────────────────────────────────────────────────────
do_uninstall() {
    print_step "执行还原（需要 sudo）"

    # 删除 symlinks
    for link in "${FOUND_SYMLINKS[@]}"; do
        sudo rm -f "$link"
        print_ok "已删除：$link"
    done

    # 删除 systemd 钩子
    if $FOUND_HOOK; then
        sudo rm -f "$HOOK_DEST"
        print_ok "已删除：$HOOK_DEST"
    fi

    # 删除 sudoers 配置
    if $FOUND_SUDOERS; then
        sudo rm -f "$SUDOERS_FILE"
        print_ok "已删除：$SUDOERS_FILE"
    fi

    # 删除桌面快捷方式
    if [ -n "$FOUND_DESKTOP" ]; then
        rm -f "$FOUND_DESKTOP"
        print_ok "已删除：$FOUND_DESKTOP"
    fi
}

# ── 完成 ──────────────────────────────────────────────────────────────────────
show_completion() {
    echo
    echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${GREEN}   还原完成${NC}"
    echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════${NC}"
    echo
    echo "  系统已还原到安装前的状态："
    echo "    • reboot/shutdown 命令恢复为系统原生命令"
    echo "    • systemd 关机钩子已移除"
    echo "    • switchwin / switchubuntu 命令已移除"
    if [ -n "${FOUND_DESKTOP:-}" ]; then
        echo "    • 桌面快捷方式已移除"
    fi
    echo
    echo -e "  ${YELLOW}注意：$SCRIPT_DIR/ 下的脚本文件未被删除${NC}"
    echo "  如需重新安装，运行：bash $SCRIPT_DIR/install.sh"
    echo
}

# ── 主流程 ────────────────────────────────────────────────────────────────────
main() {
    print_header
    scan_installed
    show_summary

    if ! confirm "确认还原以上组件？" "n"; then
        echo
        echo "  已取消还原"
        exit 0
    fi

    require_sudo
    do_uninstall
    show_completion
}

main "$@"
