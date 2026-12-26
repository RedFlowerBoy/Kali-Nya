# Kali-Nya

> 基于 Alpine Linux 3.18（x86 / i686）的 Kali 风格用户环境，面向 iSH（iOS）与 Alpine minirootfs 二次改造
> Copyright (C) 2026 RedFlowerBoy · 遵循 [GNU GPL v2.0](LICENSE)

**一条命令，把官方 Alpine 3.18 x86 minirootfs 变成 Kali 风格的工作环境。** 不需要 chroot / proot / mount，不需要预先准备任何本地二进制；`setup.sh` 自己装依赖、写配置、换源并下载配套工具。

- 下载站：<https://redflowerboy.github.io/Kali-Nya/>
- 仓库：<https://github.com/RedFlowerBoy/Kali-Nya>

## 快速开始（iSH）

### 1. 导入 rootfs

1. 下载官方 **i686** rootfs：<https://dl-cdn.alpinelinux.org/alpine/v3.18/releases/x86/alpine-minirootfs-3.18.6-x86.tar.gz>
2. iSH → 设置 → Filesystems → Import → 选择该 `.tar.gz`
3. 启动时选择 **Boot from this filesystem**

iSH 会直接进入该文件系统，**已经是 `/` 下的 root**，不要 `chroot`、`proot`、`mount` 或 `--rootfs`。

### 2. 获取并运行脚本

```sh
apk add --no-cache git
git clone https://github.com/RedFlowerBoy/Kali-Nya.git
cd Kali-Nya
sh setup.sh
```

只想取单文件也行：

```sh
wget -O setup.sh https://raw.githubusercontent.com/RedFlowerBoy/Kali-Nya/main/setup.sh
sh setup.sh
```

> 如遇 TLS 证书报错，先执行 `apk add --no-cache ca-certificates`。

### 3. 完成

脚本最后会输出：

```text
[Kali-Nya] 检测通过：fish 自启、banner、9 个工具全部就绪
[Kali-Nya] 完成。Kali-Nya 环境已就绪。
```

重新进入 iSH（或在当前 shell 执行 `fish`）即可看到龙与猫 banner 与双行提示符。

## setup.sh 做了什么

| 阶段 | 内容 |
|---|---|
| 0. 全盘检查 | 系统版本、剩余空间、apk 源、前置依赖、工具包、fish 配置、banner、登录 shell、9 个二进制落位 |
| 1. apk 源与依赖 | 缺失时写入阿里云源；安装 `curl fish sh sed grep` 对应包并二次检测 |
| 2. 工具包 | 逐包装入 `git`、`python3`、`requests`、`nmap`、`hydra`、`samba-client`、`sqlmap` 等；i686 源里没有的包自动跳过 |
| 3. fish 配置 | 写入 `~/.config/fish/config.fish`（提示符、配色、PATH、`alias john`） |
| 4. banner | 写入 `/etc/motd`（龙与猫 ASCII + 署名） |
| 5. 登录 shell | 确保 `/etc/shells` 含 fish，并改 `/etc/passwd` 让 root 默认进入 fish |
| 6. 二进制补齐 | 6.1 四线路测速筛选 → HEAD 核对全部远端大小生成清单；6.2 逐个下载/续传并落位；6.3 补 `vim92/defaults.vim` |
| 7. 最终检测 | fish 自启、banner 署名、9 个命令可命中、`/opt/john/run/john` 可执行，任一不通过即报错退出 |

**中断与重跑**：每个文件下载前先取远端大小，本地大小一致的直接跳过；半截的用 `curl -C -` 续传；每完成一个立刻 `chmod +x` 落位。下载失败时每 3 次重试自动切线路，最多 12 次。

**下载线路**（自动测速，只保留支持 HTTP 206 断点续传的线路，择优下载）：

- `https://cdn.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools`
- `https://fastly.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools`
- `https://gcore.jsdelivr.net/gh/RedFlowerBoy/Kali-Nya@gh-pages/tools`
- `https://redflowerboy.github.io/Kali-Nya/tools`

## 工具清单

| 工具 | 说明 | 落位路径 | 大小 |
|---|---|---|---|
| `john` | 离线哈希破解 | `/usr/local/bin/john`、`/opt/john/run/john` | 16.7 MB |
| `vim` | 编辑器（vim 9.2） | `/usr/bin/vim` | 3.3 MB |
| `nano` | 编辑器 | `/usr/local/bin/nano` | 738 KB |
| `ftp` | FTP 客户端 | `~/tools/scanners/ftp` | 509 KB |
| `nmap` | 端口扫描（含 NSE 脚本） | `/usr/local/bin/nmap` | 438 KB |
| `hydra` | 账号密码爆破 | `/usr/bin/hydra` | 341 KB |
| `hacktricks` | 离线 HackTricks 阅读器 | `~/bin/hacktricks` | 41 KB |
| `ssh` | 自写 SSH 客户端（OpenSSL 实现） | `~/tools/scanners/ssh` | 49 KB |
| `gobuster` | 目录 / DNS 爆破 | `/usr/bin/gobuster` | 18 KB |

<details>
<summary>SHA256 校验值</summary>

```text
e1f7254998cd0cbd86cb13859dc57207fef89726962c7bbb6605db88f2b66bd9  ftp
347f1afc4b494ddf204ac5a1ce5c05c645403ae154c0f2f71e79fd5a21691519  gobuster
aba4b1d33cde23f279b10e94f79c1b5687fc10550bcb70c3b97502fab30e39f1  hacktricks
0cbb02e009c96562c39e6b8cb040e36b282d90070a5412d1f666649730d50358  hydra
933fe2a18c3d07cc8c42569bd72f5878f16a74f74edf6e5ac3f3b35aa8751e3f  john
b80eb3f108f1d02cd0c4897a913e08d997a3f19fa0a070fdf69b958b05b71964  nano
d626de3d2f57aceecada59586a4a41b06739d04ebb773bc144c9fd002e5371d3  nmap
0796054bd78a37c9361a4186a8c6c354245dbb2bf1ef05346ae4cd7ff703bcdd  ssh
89007d9a3ac74c1ea311d8db83a0f113a732402e6dfef52c30dd1697b2e984df  vim
```

</details>

全部为 **i686 + musl** 构建。校验方式：

```sh
echo "<上述哈希>  /usr/bin/nmap" | sha256sum -c -
```

## 仓库结构

**`main` 分支**（源码与脚本）：

```text
Kali-Nya/
├── README.md     # 本说明
├── LICENSE       # GNU GPL v2.0
└── setup.sh      # 单文件安装脚本（自包含）
```

**`gh-pages` 分支**（下载站，GitHub Pages 自动发布）：

```text
├── index.html    # 下载站页面
└── tools/        # 9 个 i686 二进制 + SHA256
```

## 兼容性与已知限制

- **iSH 无 raw socket**：`masscan`、`tcpdump` 抓包一类工具无法使用；端口扫描请用 `nmap -sT -Pn -n`。
- **不要 chroot / proot**：iSH 导入 rootfs 后 `Boot from this filesystem` 直接就是 root 的 `/`，再套 chroot 反而出错。
- **部分包在 i686 源不可用**：脚本逐包安装，装不上的自动跳过（`john` 由下载站二进制补齐）。
- **不装 `openssh-client`**：`ssh` 为自写 OpenSSL 实现（支持 `ssh-ed25519` 密钥与 `curve25519-sha256` 密钥交换），可供 git 使用：
  ```sh
  export GIT_SSH_VARIANT=ssh
  export GIT_SSH_COMMAND='ssh -i /root/.ssh/id_ed25519'
  ```
  注意：该实现未做 known_hosts 主机密钥校验，请自行确认所连主机可信。
- **vim 为最小可用**：下载站只分发二进制，脚本会补一份最小 `defaults.vim`（`/usr/share/vim/vim92/defaults.vim`）避免 `E1187`，无需安装 `vim-common`。
- **存储**：全部二进制约 23 MB，另需空间给 apk 包；脚本在剩余空间不足 25 MB 时会警告。

## 安全与合规边界

内置工具仅用于**授权目标**（自有设备、靶场或公开 SRC 授权范围）。请控制扫描速率、保持低并发，不拖库、不篡改、不保存他人数据，扫描结果需人工复核。

## 许可

Copyright (C) 2026 RedFlowerBoy

本程序是自由软件：你可以在 GNU General Public License 第 2 版（GPL-2.0）的条款下再发布或修改它；本程序不附带任何担保，详见 [LICENSE](LICENSE)。
