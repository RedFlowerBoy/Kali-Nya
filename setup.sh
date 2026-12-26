#!/bin/sh
# Copyright (C) 2026 RedFlowerBoy
# Kali-Nya 一键安装脚本（单文件自包含，适用于 iSH / Alpine 3.18 i686）
# 用法：在 iSH 导入 Alpine rootfs 并 boot from this filesystem 后，直接执行：
#       sh setup.sh
# 支持中断后重复执行：先全盘检查，已完成的跳过，未完成的文件断点续传。
# 本程序为自由软件，遵循 GNU General Public License v2.0，详见 LICENSE。

set -eu

info() { printf '[Kali-Nya] %s\n' "$*"; }
die()  { printf '[Kali-Nya] ERROR: %s\n' "$*" >&2; exit 1; }

[ -f /etc/alpine-release ] || die "当前系统不是 Alpine（缺少 /etc/alpine-release）"
VER=$(sed -n 's/^\([0-9]*\.[0-9]*\).*/\1/p' /etc/alpine-release)
[ -n "$VER" ] || die "无法识别 Alpine 版本"

# 让检测阶段能看到 Kali-Nya 自己的 PATH
export PATH="$HOME/tools/scanners:$HOME/bin:$PATH"

# 二进制清单："文件名|最终落位路径"
BINS="
ftp|$HOME/tools/scanners/ftp
ssh|$HOME/tools/scanners/ssh
hacktricks|$HOME/bin/hacktricks
gobuster|/usr/bin/gobuster
hydra|/usr/bin/hydra
vim|/usr/bin/vim
john|/usr/local/bin/john
nano|/usr/local/bin/nano
nmap|/usr/local/bin/nmap
"
BIN_NAMES="ftp ssh hacktricks gobuster hydra vim john nano nmap"

# 多线路：jsDelivr CDN（读同一 gh-pages 仓库）+ GitHub Pages 原站
MIRRORS="
https://cdn.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools
https://fastly.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools
https://gcore.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools
https://redflowerboy.github.io/Kali-Nya/tools
"

# 前置依赖 "命令:apk包名"
DEPS="curl:curl fish:fish sh:busybox sed:busybox grep:busybox"
# apk 工具包清单（缺包自动跳过，不含 openssh-client：git 使用自建 ssh）
PKGS="gcompat bash coreutils findutils ca-certificates libc-utils pixman \
curl wget git tar gzip unzip zip file less tmux grep sed awk \
netcat-openbsd socat bind-tools tcpdump iproute2 \
python3 py3-pip py3-requests py3-urllib3 py3-setuptools py3-wheel \
nmap hydra john samba-client sqlmap"

# 在支持断点续传的线路间循环切换
next_mirror() {
    cur=$1; hit=0; out=""
    for u in $GOOD_MIRRORS; do
        if [ "$hit" = 1 ]; then out=$u; break; fi
        [ "$u" = "$cur" ] && hit=1
    done
    [ -n "$out" ] || out=$(printf '%s\n' "$GOOD_MIRRORS" | sed -n '1p')
    printf '%s' "$out"
}

file_size() {
    [ -f "$1" ] || { printf '0'; return; }
    wc -c < "$1" | tr -d ' '
}

# 远端文件大小：先 HEAD 取 Content-Length，取不到再用 Range 0-0 取 Content-Range
remote_size() {
    u=$1
    sz=$(curl -fsSLI --http1.1 -H 'Accept-Encoding: identity' \
         --connect-timeout 10 --max-time 25 "$u" 2>/dev/null \
         | sed -n 's/^[Cc]ontent-[Ll]ength:[[:space:]]*\([0-9][0-9]*\).*/\1/p' \
         | tail -n 1 | tr -d '\r')
    if [ -z "$sz" ]; then
        cr=$(curl -fsSL --http1.1 -r 0-0 -D - -o /dev/null \
             --connect-timeout 10 --max-time 25 "$u" 2>/dev/null \
             | sed -n 's/^[Cc]ontent-[Rr]ange:[[:space:]]*bytes[[:space:]]*0-0\/\([0-9][0-9]*\).*/\1/p' \
             | tail -n 1 | tr -d '\r')
        sz=$cr
    fi
    printf '%s' "$sz"
}

write_if_diff() {
    src=$1; dst=$2
    if [ -f "$dst" ] && cmp -s "$src" "$dst" 2>/dev/null; then
        info "  已一致，跳过: $dst"
    else
        cp -f "$src" "$dst"
        info "  已写入: $dst"
    fi
}

# ============================================================ Stage 0：全盘检查
info "===== 全盘检查 ====="
info "系统: Alpine $(cat /etc/alpine-release)（主版本 v$VER）"
SPACE_KB=$(df -Pk "$HOME" 2>/dev/null | sed -n 's/^[^ ]* *[0-9]* *[0-9]* *\([0-9]*\).*/\1/p' | sed -n '1p')
if [ -n "$SPACE_KB" ]; then
    info "可用空间: 约 $((SPACE_KB / 1024)) MB（全套二进制约 23 MB）"
    if [ "$SPACE_KB" -lt 25000 ]; then
        info "  警告: 剩余空间偏紧，可能下载失败"
    fi
fi

REPO_OK=1
if [ -f /etc/apk/repositories ]; then
    grep -q "alpine/v$VER/main" /etc/apk/repositories || REPO_OK=0
    grep -q "alpine/v$VER/community" /etc/apk/repositories || REPO_OK=0
else
    REPO_OK=0
fi
[ "$REPO_OK" = 1 ] && info "apk 源: 已就绪" || info "apk 源: 待写入（阿里云 v$VER）"

NEED_DEPS=""
for dep in $DEPS; do
    cmd=${dep%%:*}
    pkg=${dep#*:}
    if ! command -v "$cmd" >/dev/null 2>&1; then
        case " $NEED_DEPS " in *" $pkg "*) ;; *) NEED_DEPS="$NEED_DEPS $pkg" ;; esac
    fi
done
[ -n "$NEED_DEPS" ] && info "前置依赖: 缺少$NEED_DEPS" || info "前置依赖: 全部就绪"

NEED_PKGS=""
PKGS_TOTAL=0
PKGS_HAVE=0
for p in $PKGS; do
    PKGS_TOTAL=$((PKGS_TOTAL + 1))
    if apk info -e "$p" >/dev/null 2>&1; then
        PKGS_HAVE=$((PKGS_HAVE + 1))
    else
        NEED_PKGS="$NEED_PKGS $p"
    fi
done
info "apk 工具包: $PKGS_HAVE/$PKGS_TOTAL 已装${NEED_PKGS:+，待装:$NEED_PKGS}"

CFG_OK=1
[ -s "$HOME/.config/fish/config.fish" ] || CFG_OK=0
MOTD_OK=1
if ! { [ -s /etc/motd ] && grep -q 'By NyaNoFish,a.k.a RedFlowerBoy' /etc/motd; }; then
    MOTD_OK=0
fi
SHELL_OK=1
grep -q '^root:.*:/usr/bin/fish$' /etc/passwd 2>/dev/null || SHELL_OK=0
grep -qxF /usr/bin/fish /etc/shells 2>/dev/null || SHELL_OK=0
[ "$CFG_OK" = 1 ] && info "fish 配置: 已就绪" || info "fish 配置: 待写入"
[ "$MOTD_OK" = 1 ] && info "banner: 已就绪" || info "banner: 待写入"
[ "$SHELL_OK" = 1 ] && info "登录 shell: fish 已就绪" || info "登录 shell: 待设置"

LOCAL_OK=0
LOCAL_MISS=""
while IFS='|' read -r name dst; do
    [ -n "$name" ] || continue
    if [ -x "$dst" ] && [ "$(file_size "$dst")" -gt 0 ]; then
        LOCAL_OK=$((LOCAL_OK + 1))
    else
        LOCAL_MISS="$LOCAL_MISS $name"
    fi
done <<EOF
$BINS
EOF
info "二进制落位: $LOCAL_OK/9 已存在${LOCAL_MISS:+，待补齐:$LOCAL_MISS}"
info "===== 检查结束，开始补齐 ====="

# ------------------------------------------------------- 1. apk 源与前置依赖
if [ "$REPO_OK" = 0 ]; then
    if [ -f /etc/apk/repositories ] && [ ! -f /etc/apk/repositories.kali-nya.bak ]; then
        cp -f /etc/apk/repositories /etc/apk/repositories.kali-nya.bak
    fi
    cat > /etc/apk/repositories <<EOF
https://mirrors.aliyun.com/alpine/v$VER/main
https://mirrors.aliyun.com/alpine/v$VER/community
EOF
    info "已写入阿里云 apk 源（原文件备份为 repositories.kali-nya.bak）"
fi

if [ -n "$NEED_DEPS" ] || [ -n "$NEED_PKGS" ]; then
    info "更新 apk 索引 ..."
    apk update || die "apk 索引更新失败，请检查网络"
fi
if [ -n "$NEED_DEPS" ]; then
    apk add --no-cache $NEED_DEPS || die "前置依赖安装失败:$NEED_DEPS"
    for dep in $DEPS; do
        cmd=${dep%%:*}
        command -v "$cmd" >/dev/null 2>&1 || die "依赖检测失败: 仍找不到 $cmd"
    done
    info "前置依赖检测全部通过"
fi

# ------------------------------------------------------- 2. 工具包（只装缺的）
if [ -n "$NEED_PKGS" ]; then
    info "逐包装入缺失的工具包（不可用包自动跳过）..."
    for p in $NEED_PKGS; do
        if apk add --no-cache "$p" >/dev/null 2>&1; then
            info "  已装: $p"
        else
            info "  跳过不可用包: $p"
        fi
    done
fi

# ------------------------------------------------------- 3. fish 配置
mkdir -p "$HOME/.config/fish"
CFG_TMP=/tmp/kalinya-config.fish.$$
cat > "$CFG_TMP" <<'FISH'
set fish_greeting ""

function fish_prompt
    printf '%sroot@kali-nya%s➜%s%s%s❯ ' (set_color -o red) (set_color normal) (set_color -o blue) (prompt_pwd) (set_color normal)
end

set -g fish_color_command blue
set -g fish_color_param yellow
set -g fish_color_quote magenta
set -g fish_color_error red
set -g fish_color_valid_path --underline

set -gx PATH $PATH /usr/local/bin
alias john /opt/john/run/john
set -g fish_user_paths ~/bin $fish_user_paths
function fish_prompt
    set -l uc red
    set -l sym '#'
    if test (id -u) -ne 0
        set uc green
        set sym '$'
    end
    echo (set_color cyan)'┌──('(set_color $uc)(whoami)(set_color normal)'@'(set_color $uc)(hostname -s)(set_color normal)(set_color cyan)')-['(set_color normal)(prompt_pwd)(set_color cyan)']'(set_color normal)
    echo -n (set_color cyan)'└─'(set_color $uc)$sym(set_color normal)' '
end
set -gx PATH $HOME/tools/scanners $PATH
FISH
write_if_diff "$CFG_TMP" "$HOME/.config/fish/config.fish"
rm -f "$CFG_TMP"

# ------------------------------------------------------------- 4. banner
MOTD_TMP=/tmp/kalinya-motd.$$
printf '\033[0;31m' > "$MOTD_TMP"
cat >> "$MOTD_TMP" <<'MOTD'
     ...:::--==+++=-==++=:
    .:--======---------=+*#%
  .....      .:=+**+==+++*+**       ..
       .:--==+=-.          #%%+++*#%#*=.:.
     .::.               :%%%.       -=###%%*
                        %%*              +#%**
                        .%%%+:
                           =#%#*+++**#%%%*=- 
     |\      _,,,---,,_                .=***++-+.
     /,`.-'`'    -.  ;-;;,_                 -#=:+=
    |,4-  ) )-,_. ,\ (  `'-'                  ** -
   '---''(_/--'  `-'\_)                        =
  _  __      _ _    _   _
 | |/ /__ _ | (_)  | \ | |_   _  __ _
 | ' // _` || | |  |  \| | | | |/ _` |
 | . \ (_| || | |  | |\  | |_| | (_| |
 |_|\_\__,_||_|_|  |_| \_|\__, |\__,_|
                           |___/
MOTD
printf '\033[0m\n' >> "$MOTD_TMP"
printf '\033[36m[ Kali-Nya Environment Ready ]\033[0m\n' >> "$MOTD_TMP"
printf "\033[33m[ Type 'kali-check' to verify environment ]\033[0m\n" >> "$MOTD_TMP"
printf '\033[1;35m[ By NyaNoFish,a.k.a RedFlowerBoy ]\033[0m\n' >> "$MOTD_TMP"
printf '===================================================\n' >> "$MOTD_TMP"
write_if_diff "$MOTD_TMP" /etc/motd
rm -f "$MOTD_TMP"

# ------------------------------------------------------- 5. 登录 shell 设为 fish
grep -qxF /usr/bin/fish /etc/shells 2>/dev/null || echo /usr/bin/fish >> /etc/shells
if ! grep -q '^root:.*:/usr/bin/fish$' /etc/passwd; then
    sed -i 's|^root:.*|root:x:0:0:root:/root:/usr/bin/fish|' /etc/passwd
    info "已将 root 登录 shell 设为 /usr/bin/fish"
fi

# ------------------------------------------- 6. 校验并补齐 i686 二进制
# 只从支持 HTTP 206 断点续传的线路中选最快，避免 -C - 卡住重下
mkdir -p "$HOME/tools/scanners" "$HOME/bin" /usr/local/bin /opt/john/run

info "===== 校验二进制完整性 ====="
PAGES=""
GOOD_MIRRORS=""
if [ -n "$LOCAL_MISS" ]; then
    info "测速选择最快且支持断点续传的线路 ..."
    HDR_TMP=/tmp/kalinya-hdr.$$
    BEST=0
    for u in $MIRRORS; do
        sp=$(curl -fsSL --http1.1 -r 0-65535 --connect-timeout 8 --max-time 15 \
             -D "$HDR_TMP" -o /dev/null -w '%{speed_download}' "$u/ftp" 2>/dev/null) || continue
        if ! grep -qi '^HTTP/1.1 206' "$HDR_TMP" 2>/dev/null; then
            info "  跳过（不支持断点续传）: $u"
            continue
        fi
        sp=${sp%%.*}
        [ -n "$sp" ] || continue
        GOOD_MIRRORS="$GOOD_MIRRORS $u"
        info "  测速 ${sp} B/s  $u"
        if [ "$sp" -gt "$BEST" ] 2>/dev/null; then
            BEST=$sp; PAGES=$u
        fi
    done
    rm -f "$HDR_TMP"
    [ -n "$PAGES" ] || die "没有可用的断点续传线路，请检查网络"
else
    for u in $MIRRORS; do
        if [ -n "$(remote_size "$u/ftp")" ]; then
            GOOD_MIRRORS="$GOOD_MIRRORS $u"
            [ -n "$PAGES" ] || PAGES=$u
        fi
    done
fi

if [ -n "$PAGES" ]; then
    info "当前线路: $PAGES"
    SIZE_TMP=/tmp/kalinya-sizes.$$

    # 6.1 先全盘核对远端大小，生成待办清单（核对完成前不下载任何文件）
    info "全盘核对 9 个二进制的远端大小 ..."
    : > "$SIZE_TMP"
    PLAN=""
    OK_COUNT=0
    NEED_COUNT=0
    while IFS='|' read -r name dst; do
        [ -n "$name" ] || continue
        rsize=""
        tries=0
        url=$PAGES
        while [ "$tries" -lt 4 ]; do
            rsize=$(remote_size "$url/$name") || rsize=""
            [ -n "$rsize" ] && break
            url=$(next_mirror "$url")
            tries=$((tries + 1))
        done
        if [ -z "$rsize" ]; then
            if [ -x "$dst" ]; then
                info "  无法核对远端大小，保留本地文件: $name"
                continue
            fi
            die "无法获取 $name 的文件大小（下载站可能异常）"
        fi
        printf '%s %s\n' "$name" "$rsize" >> "$SIZE_TMP"
        lsize=$(file_size "$dst")
        if [ -x "$dst" ] && [ "$lsize" = "$rsize" ]; then
            OK_COUNT=$((OK_COUNT + 1))
            info "  已完整，跳过: $name ($rsize B)"
        else
            NEED_COUNT=$((NEED_COUNT + 1))
            PLAN="$PLAN $name"
            info "  待补齐: $name (本地 $lsize / 远端 $rsize B)"
        fi
    done <<EOF
$BINS
EOF
    info "核对完成: 已完整 $OK_COUNT 个，待下载/续传 $NEED_COUNT 个"

    # 6.2 按清单逐个下载，边下边落位（中断后只影响当前这一个）
    while IFS='|' read -r name dst; do
        [ -n "$name" ] || continue
        case " $PLAN " in *" $name "*) ;; *) continue ;; esac
        rsize=$(grep "^$name " "$SIZE_TMP" | cut -d' ' -f2) || rsize=""
        [ -n "$rsize" ] || continue
        lsize=$(file_size "$dst")
        if [ "$lsize" -gt "$rsize" ]; then
            rm -f "$dst"
            lsize=0
        fi
        if [ "$lsize" -gt 0 ]; then
            info "  断点续传 $name ($lsize/$rsize B) ..."
            RANGE_OPT="-C -"
        else
            info "  下载 $name ($rsize B) ..."
            RANGE_OPT=""
        fi
        url=$PAGES
        n=0
        ok=0
        while [ "$n" -lt 12 ]; do
            if curl -fSL --http1.1 $RANGE_OPT --connect-timeout 12 --max-time 300 \
                 -o "$dst" "$url/$name"; then
                RANGE_OPT="-C -"
                if [ "$(file_size "$dst")" = "$rsize" ]; then
                    ok=1
                    break
                fi
                info "  $name 大小不符，继续续传 ..."
            fi
            n=$((n + 1))
            info "  $name 中断，续传 ($n/12) ..."
            RANGE_OPT="-C -"
            if [ $((n % 3)) -eq 0 ]; then
                url=$(next_mirror "$url")
                info "  切换线路: $url"
            fi
        done
        [ "$ok" = 1 ] || die "下载失败: $name（已完成的文件已落位，重跑 sh setup.sh 可续传）"
        chmod +x "$dst"
        if [ "$name" = john ]; then
            cp -f "$dst" /opt/john/run/john
        fi
        info "  已落位: $name -> $dst"
    done <<EOF
$BINS
EOF
    rm -f "$SIZE_TMP"
else
    info "下载线路不可达，沿用已落位的本地二进制"
fi

# ------------------------------------------------------- 6.3 vim runtime
# 下载站的 vim 9.2 只带二进制，补一个最小 defaults.vim 避免 E1187
mkdir -p /usr/share/vim/vim92
if [ ! -s /usr/share/vim/vim92/defaults.vim ]; then
    printf 'set nocompatible\nset backspace=indent,eol,start\n' > /usr/share/vim/vim92/defaults.vim
fi

# ------------------------------------------------------- 7. 最终检测（不通过则报错）
info "开始检测安装结果 ..."

[ -s "$HOME/.config/fish/config.fish" ] || die "检测失败: config.fish 未写入"
grep -qxF '/usr/bin/fish' /etc/shells 2>/dev/null || die "检测失败: /etc/shells 缺少 fish"
grep -q '^root:.*:/usr/bin/fish$' /etc/passwd || die "检测失败: root 登录 shell 不是 fish"
[ -s /etc/motd ] && grep -q 'By NyaNoFish,a.k.a RedFlowerBoy' /etc/motd || die "检测失败: /etc/motd 缺少署名"

for f in $BIN_NAMES; do
    command -v "$f" >/dev/null 2>&1 || die "检测失败: PATH 中找不到 $f"
done

[ -x /opt/john/run/john ] || die "检测失败: /opt/john/run/john 不可执行"
info "检测通过：fish 自启、banner、9 个工具全部就绪"
info "完成。Kali-Nya 环境已就绪。"
