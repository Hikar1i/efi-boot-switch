#!/bin/bash
# =============================================================================
# EFI Boot Switch - 交互式安装脚本
# 功能：在双系统（Ubuntu + 其他系统）环境下，确保每次关机/重启后自动回到 Ubuntu
# 用法：bash install.sh
# =============================================================================

set -e

# ── 颜色定义 ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# ── 常量 ──────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="$SCRIPT_DIR/templates"
ICONS_DIR="$SCRIPT_DIR/.icons"
HOOK_NAME="set-ubuntu-bootnext.shutdown"
HOOK_DEST="/lib/systemd/system-shutdown/$HOOK_NAME"
SUDOERS_FILE="/etc/sudoers.d/efi-boot-switch"
DESKTOP_FILE_NAME="Switch_to_Windows.desktop"

# ── 工具函数 ──────────────────────────────────────────────────────────────────
print_header() {
    echo
    echo -e "${BOLD}${CYAN}══════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${CYAN}   EFI Boot Switch - 安装程序${NC}"
    echo -e "${BOLD}${CYAN}══════════════════════════════════════════════════${NC}"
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

print_error() {
    echo -e "  ${RED}✗${NC} $1"
}

confirm() {
    # $1: 提示语  $2: 默认值(y/n)，默认为 y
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

press_enter_to_continue() {
    echo
    read -rp "  按 Enter 继续..." _
}

require_sudo() {
    # 确保 sudo 凭证已缓存，避免后续操作中途弹出密码提示
    if ! sudo -n true 2>/dev/null; then
        echo
        echo -e "  ${YELLOW}以下操作需要 sudo 权限，请输入密码：${NC}"
        sudo true
    fi
}

# ── 步骤 0：前置检查 ───────────────────────────────────────────────────────────
check_prerequisites() {
    print_step "前置检查"

    # 检查是否为 Linux
    if [ "$(uname -s)" != "Linux" ]; then
        print_error "此脚本仅支持 Linux 系统"
        exit 1
    fi

    # 检查 efibootmgr
    if ! command -v efibootmgr &>/dev/null; then
        print_error "未找到 efibootmgr，请先安装：sudo apt install efibootmgr"
        exit 1
    fi

    # 检查 EFI 系统是否可访问
    if ! efibootmgr &>/dev/null; then
        print_error "无法读取 EFI 变量，请确认系统以 UEFI 模式启动，且 efivarfs 已挂载"
        exit 1
    fi

    # 检查模板目录
    if [ ! -d "$TEMPLATES_DIR" ]; then
        print_error "模板目录不存在：$TEMPLATES_DIR"
        print_error "请确认脚本从项目根目录运行"
        exit 1
    fi

    local required_tpls=(reboot.tpl shutdown.tpl switch-to-windows.tpl switch-to-ubuntu.tpl systemd-hook.tpl desktop.tpl)
    for tpl in "${required_tpls[@]}"; do
        if [ ! -f "$TEMPLATES_DIR/$tpl" ]; then
            print_error "缺少模板文件：templates/$tpl"
            exit 1
        fi
    done

    print_ok "efibootmgr 可用"
    print_ok "模板文件完整"
}

# ── 步骤 1：显示 EFI 引导条目 ──────────────────────────────────────────────────
show_efi_entries() {
    print_step "当前 EFI 引导条目"
    echo
    efibootmgr | grep -E '^Boot[0-9A-Fa-f]{4}' | while IFS= read -r line; do
        echo "    $line"
    done
    echo
    echo "  当前引导：$(efibootmgr | grep BootCurrent)"
    echo "  引导顺序：$(efibootmgr | grep BootOrder)"
}

# ── 步骤 2：识别 Ubuntu EFI 编号 ───────────────────────────────────────────────
detect_ubuntu_boot() {
    print_step "识别当前系统（Ubuntu）的 EFI 编号"

    # 自动识别：使用 BootCurrent（最可靠，表示"现在是从哪里启动的"）
    local auto_detected
    auto_detected=$(efibootmgr | grep BootCurrent | awk '{print $2}')
    local auto_name
    auto_name=$(efibootmgr | grep "^Boot${auto_detected}\*" | sed 's/Boot[0-9A-Fa-f]*\* //')

    if [ -n "$auto_detected" ]; then
        echo
        echo -e "  自动识别到当前系统：${GREEN}Boot${auto_detected}${NC}（$auto_name）"
        echo
        if confirm "使用此编号作为 Ubuntu 的 EFI 编号？"; then
            UBUNTU_BOOT="$auto_detected"
            return
        fi
    else
        print_warn "无法自动识别当前系统编号"
    fi

    # 手动选择
    echo
    echo "  请从上方列表中输入 Ubuntu 对应的 EFI 编号（4位十六进制，如 0000）："
    while true; do
        read -rp "  Ubuntu EFI 编号 > " input
        input="${input^^}" # 转大写
        input="${input#BOOT}" # 去掉可能带的 Boot 前缀
        if [[ "$input" =~ ^[0-9A-F]{4}$ ]]; then
            # 验证该条目存在
            if efibootmgr | grep -q "^Boot${input}"; then
                UBUNTU_BOOT="$input"
                local entry_name
                entry_name=$(efibootmgr | grep "^Boot${input}\*" | sed 's/Boot[0-9A-Fa-f]*\* //')
                print_ok "已选择：Boot${UBUNTU_BOOT}（$entry_name）"
                return
            else
                print_error "未找到 Boot${input}，请重新输入"
            fi
        else
            print_error "格式错误，请输入4位十六进制数字（如 0000）"
        fi
    done
}

# ── 步骤 3：识别 Windows EFI 编号 ──────────────────────────────────────────────
detect_windows_boot() {
    print_step "识别目标系统（Windows）的 EFI 编号"

    # 自动识别：匹配名称含 "Windows Boot Manager" 的条目
    local auto_detected
    auto_detected=$(efibootmgr | grep -i "Windows Boot Manager" | grep -oP 'Boot\K[0-9A-Fa-f]{4}' | head -1)

    if [ -n "$auto_detected" ]; then
        local auto_name
        auto_name=$(efibootmgr | grep "^Boot${auto_detected}\*" | sed 's/Boot[0-9A-Fa-f]*\* //')
        echo
        echo -e "  自动识别到 Windows：${GREEN}Boot${auto_detected}${NC}（$auto_name）"
        echo
        if confirm "使用此编号作为 Windows 的 EFI 编号？"; then
            WINDOWS_BOOT="$auto_detected"
            return
        fi
    else
        print_warn "未找到名称为 'Windows Boot Manager' 的条目"
    fi

    # 手动选择
    echo
    echo "  请从上方列表中输入想要切换到的系统对应的 EFI 编号（4位十六进制，如 0003）："
    while true; do
        read -rp "  目标系统 EFI 编号 > " input
        input="${input^^}"
        input="${input#BOOT}"
        if [[ "$input" =~ ^[0-9A-F]{4}$ ]]; then
            if efibootmgr | grep -q "^Boot${input}"; then
                WINDOWS_BOOT="$input"
                local entry_name
                entry_name=$(efibootmgr | grep "^Boot${input}\*" | sed 's/Boot[0-9A-Fa-f]*\* //')
                print_ok "已选择：Boot${WINDOWS_BOOT}（$entry_name）"
                return
            else
                print_error "未找到 Boot${input}，请重新输入"
            fi
        else
            print_error "格式错误，请输入4位十六进制数字（如 0003）"
        fi
    done
}

# ── 步骤 4：显示安装摘要并确认 ────────────────────────────────────────────────
show_summary() {
    local ubuntu_name windows_name
    ubuntu_name=$(efibootmgr | grep "^Boot${UBUNTU_BOOT}" | sed 's/Boot[0-9A-Fa-f]*\*\? //')
    windows_name=$(efibootmgr | grep "^Boot${WINDOWS_BOOT}" | sed 's/Boot[0-9A-Fa-f]*\*\? //')

    print_step "安装摘要"
    echo
    echo -e "  本机系统（Ubuntu）：${GREEN}Boot${UBUNTU_BOOT}${NC}（$ubuntu_name）"
    echo -e "  切换目标（Windows）：${GREEN}Boot${WINDOWS_BOOT}${NC}（$windows_name）"
    echo
    echo "  将要执行的操作："
    echo "    1. 生成脚本到项目目录："
    echo "       $SCRIPT_DIR/reboot"
    echo "       $SCRIPT_DIR/shutdown"
    echo "       $SCRIPT_DIR/switch-to-windows.sh"
    echo "       $SCRIPT_DIR/switch-to-ubuntu.sh"
    echo "    2. 安装 systemd 关机钩子："
    echo "       $HOOK_DEST"
    echo "    3. 创建命令行快捷链接："
    echo "       /usr/local/bin/reboot    -> $SCRIPT_DIR/reboot"
    echo "       /usr/local/bin/shutdown  -> $SCRIPT_DIR/shutdown"
    echo "       /usr/local/bin/switchwin -> $SCRIPT_DIR/switch-to-windows.sh"
    echo "       /usr/local/bin/switchubuntu -> $SCRIPT_DIR/switch-to-ubuntu.sh"
    echo
}

# ── 生成文件的辅助函数 ─────────────────────────────────────────────────────────
render_template() {
    local tpl="$1"
    local dest="$2"
    sed \
        -e "s/__UBUNTU_BOOT__/${UBUNTU_BOOT}/g" \
        -e "s/__WINDOWS_BOOT__/${WINDOWS_BOOT}/g" \
        -e "s|__ICONS_DIR__|${ICONS_DIR}|g" \
        "$TEMPLATES_DIR/$tpl" > "$dest"
}

# ── 步骤 5a：生成脚本到项目目录 ───────────────────────────────────────────────
install_project_scripts() {
    print_step "生成项目脚本"

    # reboot 和 shutdown 包装脚本
    render_template reboot.tpl "$SCRIPT_DIR/reboot"
    chmod 755 "$SCRIPT_DIR/reboot"
    print_ok "生成：$SCRIPT_DIR/reboot"

    render_template shutdown.tpl "$SCRIPT_DIR/shutdown"
    chmod 755 "$SCRIPT_DIR/shutdown"
    print_ok "生成：$SCRIPT_DIR/shutdown"

    # 切换脚本
    render_template switch-to-windows.tpl "$SCRIPT_DIR/switch-to-windows.sh"
    chmod 755 "$SCRIPT_DIR/switch-to-windows.sh"
    print_ok "生成：$SCRIPT_DIR/switch-to-windows.sh"

    render_template switch-to-ubuntu.tpl "$SCRIPT_DIR/switch-to-ubuntu.sh"
    chmod 755 "$SCRIPT_DIR/switch-to-ubuntu.sh"
    print_ok "生成：$SCRIPT_DIR/switch-to-ubuntu.sh"
}

# ── 步骤 5b：安装 systemd 钩子（需要 sudo）────────────────────────────────────
install_systemd_hook() {
    print_step "安装 systemd 关机钩子（需要 sudo）"
    echo
    echo -e "  将安装到：${BOLD}$HOOK_DEST${NC}"
    echo "  此钩子在每次关机/重启时执行，确保下次仍进入 Ubuntu"
    press_enter_to_continue

    # 渲染到临时文件再 sudo 复制，避免 sudo tee 权限问题
    local tmp_hook
    tmp_hook=$(mktemp)
    render_template systemd-hook.tpl "$tmp_hook"

    sudo cp "$tmp_hook" "$HOOK_DEST"
    sudo chmod 755 "$HOOK_DEST"
    sudo chown root:root "$HOOK_DEST"
    rm -f "$tmp_hook"

    print_ok "已安装：$HOOK_DEST"
}

# ── 步骤 5c：创建 /usr/local/bin/ 快捷链接（需要 sudo）────────────────────────
install_symlinks() {
    print_step "创建命令行快捷链接（需要 sudo）"
    echo
    echo "  将在 /usr/local/bin/ 下创建以下链接，覆盖系统默认命令："
    echo "    reboot    -> $SCRIPT_DIR/reboot"
    echo "    shutdown  -> $SCRIPT_DIR/shutdown"
    echo "    switchwin -> $SCRIPT_DIR/switch-to-windows.sh"
    echo "    switchubuntu -> $SCRIPT_DIR/switch-to-ubuntu.sh"
    press_enter_to_continue

    local links=(
        "reboot:$SCRIPT_DIR/reboot"
        "shutdown:$SCRIPT_DIR/shutdown"
        "switchwin:$SCRIPT_DIR/switch-to-windows.sh"
        "switchubuntu:$SCRIPT_DIR/switch-to-ubuntu.sh"
    )

    for entry in "${links[@]}"; do
        local link_name="${entry%%:*}"
        local link_target="${entry#*:}"
        local link_path="/usr/local/bin/$link_name"

        if [ -e "$link_path" ] && [ ! -L "$link_path" ]; then
            print_warn "/usr/local/bin/$link_name 已存在且不是 symlink，跳过（请手动处理）"
            continue
        fi

        sudo ln -sf "$link_target" "$link_path"
        print_ok "创建：$link_path -> $link_target"
    done
}

# ── 步骤 5d：配置 sudoers（可选）─────────────────────────────────────────────
install_sudoers() {
    print_step "配置 sudo 免密码（可选）"
    echo
    echo "  为避免桌面图标点击或脚本运行时弹出 sudo 密码提示，"
    echo "  可以为以下命令配置免密码执行："
    echo "    /usr/bin/efibootmgr"
    echo "    /sbin/reboot"
    echo "    /sbin/shutdown"
    echo
    echo -e "  ${YELLOW}注意：此操作会将配置写入 $SUDOERS_FILE${NC}"
    echo

    if ! confirm "是否配置 sudo 免密码？（推荐：远程服务器场景下选 Y）" "y"; then
        print_warn "跳过 sudoers 配置，你可以之后手动添加"
        return
    fi

    local current_user="${SUDO_USER:-$USER}"
    local sudoers_content="# EFI Boot Switch - 允许免密码执行 EFI 相关命令
$current_user ALL=(ALL) NOPASSWD: /usr/bin/efibootmgr
$current_user ALL=(ALL) NOPASSWD: /sbin/reboot
$current_user ALL=(ALL) NOPASSWD: /sbin/shutdown
"
    # 写入临时文件并用 visudo -c 验证语法
    local tmp_sudoers
    tmp_sudoers=$(mktemp)
    echo "$sudoers_content" > "$tmp_sudoers"

    if sudo visudo -c -f "$tmp_sudoers" &>/dev/null; then
        sudo cp "$tmp_sudoers" "$SUDOERS_FILE"
        sudo chmod 440 "$SUDOERS_FILE"
        rm -f "$tmp_sudoers"
        print_ok "sudoers 配置已写入：$SUDOERS_FILE"
        print_ok "用户 $current_user 现在可免密码执行 efibootmgr/reboot/shutdown"
    else
        rm -f "$tmp_sudoers"
        print_error "sudoers 语法验证失败，跳过配置"
    fi
}

# ── 步骤 5e：安装桌面快捷方式（可选）────────────────────────────────────────
install_desktop_icon() {
    print_step "添加桌面快捷方式（可选）"
    echo
    echo "  可在桌面创建「Switch To Windows」图标，点击即可切换系统并重启"
    echo

    if ! confirm "是否添加桌面快捷方式？" "y"; then
        print_warn "跳过桌面快捷方式"
        return
    fi

    # 检查图标文件
    if [ ! -f "$ICONS_DIR/os_windows.png" ]; then
        print_warn "图标文件不存在：$ICONS_DIR/os_windows.png，跳过"
        return
    fi

    # 确定桌面目录
    local desktop_dir
    # 优先读取 xdg 用户目录配置
    if [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" ]; then
        # shellcheck source=/dev/null
        source "${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" 2>/dev/null || true
    fi
    desktop_dir="${XDG_DESKTOP_DIR:-$HOME/Desktop}"

    if [ ! -d "$desktop_dir" ]; then
        print_warn "桌面目录不存在：$desktop_dir"
        echo
        read -rp "  请手动输入桌面目录路径（直接回车跳过）: " custom_dir
        if [ -z "$custom_dir" ] || [ ! -d "$custom_dir" ]; then
            print_warn "跳过桌面快捷方式"
            return
        fi
        desktop_dir="$custom_dir"
    fi

    local desktop_dest="$desktop_dir/$DESKTOP_FILE_NAME"

    # 渲染模板（填入图标绝对路径）
    render_template desktop.tpl "$desktop_dest"
    chmod +x "$desktop_dest"
    print_ok "已创建：$desktop_dest"

    # 信任该 .desktop 文件，使 GNOME 直接显示图标（不弹「不信任」提示）
    if command -v gio &>/dev/null; then
        gio set "$desktop_dest" metadata::trusted true 2>/dev/null && \
            print_ok "已通过 gio 标记为受信任，桌面图标将直接显示" || \
            print_warn "gio 标记受信任失败，首次点击时可能需要右键 → 允许运行"
    else
        print_warn "未找到 gio 命令，首次点击图标时请右键 → 允许运行"
    fi

    DESKTOP_INSTALLED="$desktop_dest"
}

# ── 步骤 6：安装完成摘要 ───────────────────────────────────────────────────────
show_completion() {
    echo
    echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${GREEN}   安装完成！${NC}"
    echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════${NC}"
    echo
    echo "  安装后的行为："
    echo "    • 无论通过 GUI 按钮还是命令行关机/重启，下次均自动进入 Ubuntu"
    echo "    • 执行 switchwin 命令可切换到 Windows（重启后进入，之后自动回 Ubuntu）"
    echo "    • 执行 switchubuntu 命令可在 Windows 启动后切回 Ubuntu"
    if [ -n "${DESKTOP_INSTALLED:-}" ]; then
        echo "    • 桌面快捷方式已创建，可直接点击切换到 Windows"
    fi
    echo
    echo "  常用命令："
    echo -e "    ${CYAN}switchwin${NC}            切换到 Windows 并重启"
    echo -e "    ${CYAN}switchwin shutdown${NC}   切换到 Windows 并关机"
    echo -e "    ${CYAN}switchwin set${NC}        仅设置 BootNext，不重启"
    echo -e "    ${CYAN}switchubuntu${NC}         切换回 Ubuntu 并重启"
    echo
    echo "  如需卸载，运行："
    echo -e "    ${CYAN}bash $SCRIPT_DIR/uninstall.sh${NC}"
    echo
}

# ── 主流程 ────────────────────────────────────────────────────────────────────
main() {
    print_header
    check_prerequisites
    show_efi_entries
    detect_ubuntu_boot
    detect_windows_boot
    show_summary

    echo
    if ! confirm "确认以上信息，开始安装？" "y"; then
        echo
        echo "  已取消安装"
        exit 0
    fi

    require_sudo

    install_project_scripts
    install_systemd_hook
    install_symlinks
    install_sudoers
    install_desktop_icon
    show_completion
}

main "$@"
