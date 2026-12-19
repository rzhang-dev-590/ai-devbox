# ai-devbox

**中文** · [English](#english)

一个给 AI（和你自己）用的开发容器：Debian slim + SSH，模型通过 SSH 以受限账号 `ai` 工作，你用 `dev` 账号。镜像里**不预装开发工具**，用一个配置文件 `tools.conf` 说明你要什么，装一次，之后重建镜像也不用重装。

- **两个账号，互不信任**：`dev`（你，有 sudo）和 `ai`（模型，没有 sudo，只能通过 `ai-apt` 按精确包名装 Debian 软件包）。两把密钥分开，`ai` 的家目录和你的分开。
- **`ai` 够不到你的内网**：启动时用 iptables 禁止 `ai` 用户访问私有地址（局域网、其他容器、宿主机、链路本地），互联网照常。需要的例外用 `AI_ALLOW_CIDRS`。没有 `NET_ADMIN` 就**拒绝启动**，而不是悄悄不设防。
- **`shot <url>`**：无头 Chromium 把网页截成图（也可输出 PDF 或渲染后的 HTML），让模型“看”网页。`xshot -- 命令`：在虚拟屏幕上运行带窗口的程序（Wine、Java、Qt、Tk…）并截图，不需要桌面。
- **工具按配方安装**：`tools.conf` 里一行一个配方（java、go、rust、python、c、tex、texstudio、windows、gui、node、office、utils），`sudo devbox-setup` 安装；Go、Rust、.NET 放在 `./data/opt`，apt 包的清单记在 `./data/state`，镜像重建后自动补回。自己的配方放 `./my-recipes`。
- **桌面可选**：`:desktop` 镜像在基础镜像上加 XFCE（VNC + noVNC，浏览器打开），设 `DESKTOP=1` 才启动。TeXstudio、Wine 窗口等图形程序在这里显示。
- **持久化全是本地目录**（`./data/...`），不用 Docker 数据卷；不挂 `docker.sock`；不定时重建；镜像里没有任何个人信息。

## 快速开始

```bash
cp .env.example .env                      # PUID/PGID 改成你自己的；按需改 TZ
cp tools.example.conf tools.conf          # 删掉不要的行；第一次先留几行，texlive-full 约 5 GB
mkdir -p data/{dev,ai,state,opt,ssh-host,keys}
cp ~/.ssh/id_ed25519.pub data/keys/dev.pub          # 你的公钥
ssh-keygen -t ed25519 -N '' -f ai_key && mv ai_key.pub data/keys/ai.pub   # 给 AI 单独一把；私钥交给插件，别和你的混用
docker compose up -d
ssh -p 2222 dev@127.0.0.1                 # 你
sudo devbox-setup                         # 按 tools.conf 安装（可以反复运行，只补缺的）
```

`data/ai` 里的所有权会被改成 `AI_UID`，`data/dev` 归 `PUID`；这是为了让两个账号只能碰各自的目录。

### 给 mnemo-plugin 用

两个容器放在同一个 Docker 网络里（compose 里的 `networks` 注释），插件的 `.env`：

```
DEV_SSH_HOST=devbox
DEV_SSH_USER=ai
DEV_SSH_KEY=/run/secrets/dev_ssh          # 上面生成的 ai_key，只读挂载进插件容器
DEV_SSH_ROOT=/home/ai/work                # 模型的工作目录；cwd 不能跑出这里
DEV_INBOX=inbox                           # 用户发来的文件落在 /home/ai/work/inbox
```

插件第一次连接会记住主机密钥，`data/ssh-host` 保证重建后不变。非交互的 `ssh ai@devbox 命令` 也能用到装好的工具（PATH 通过 `/etc/environment` 提供）。

## 目录里有什么

| 路径（宿主机） | 容器内 | 内容 |
|---|---|---|
| `data/dev` | `/home/dev` | 你的家目录 |
| `data/ai` | `/home/ai` | 模型的家目录；`work/` 是工作区，`work/inbox/` 收文件，`work/shots/` 放截图 |
| `data/state` | `/var/lib/devbox` | `ai-apt` 的安装记录、环境片段、日志 |
| `data/opt` | `/opt/devbox` | Go、Rust、.NET、uv 等非 apt 工具 |
| `data/ssh-host` | `/etc/ssh/hostkeys` | SSH 主机密钥 |
| `data/keys` | `/keys`（只读） | `dev.pub`、`ai.pub`，只放公钥 |

## 配方

`devbox-setup --list` 列出全部。`tools.example.conf` 是一份完整示例：Java、Go、Rust（含 Windows 目标）、Python（含 uv）、C/C++、Node、`texlive-full`、TeXstudio、Office 工具、Windows 开发套装（mingw-w64、NSIS、Wine、winetricks、能编译 WinForms/WPF 的 .NET SDK）、GUI 调试（Xvfb、GTK/Qt/SDL 头文件）、常用命令行工具。

做 Windows 窗口程序的两种看法：
- 不要桌面：`xshot -t 5 -- wine hello.exe` 或 `xshot -- java -jar app.jar`，得到一张窗口截图。
- 要桌面：用 `:desktop` 镜像，`DESKTOP=1`、`VNC_PASSWORD=...`，浏览器打开 `http://127.0.0.1:6080/vnc.html`，在里面用 `dev` 账号运行程序。

自己的配方：一个 bash 脚本放在 `./my-recipes/名字.sh`（见 `examples/recipes.d/zig.sh`），`tools.conf` 里写 `名字 key=value`，脚本里用 `dbx_apt_need`、`dbx_fetch`、`dbx_env_prepend`、`dbx_opt`。

## 安全说明

- `ai-apt` 只接受精确的包名（不能带选项、路径、URL、版本号、通配符），不能加软件源，并拒绝 `sudo`、`docker*`、`systemd*`、`libpam*`、`openssh-*` 等能扩大权限的包。软件包的安装脚本仍然是以 root 运行的，所以 `ai` 能装的是**官方源里的任何包**：如果你不接受这一点，把 `ai` 从 sudoers 里去掉（删掉 `config/sudoers-ai`），自己装。
- `ai` 的网络限制靠 `NET_ADMIN`，只在启动时用；`ai` 自己没有这个能力。`no-new-privileges` 不能开（sudo 需要 setuid）。
- 容器里的 `dev` 有无密码 sudo，等同于容器内 root。不要把不信任的东西放到 `dev` 下面运行；`DEV_SUDO=0` 可以关掉。
- 授权的公钥在每次启动时复制成 root 所有的文件，所以宿主机上的文件权限不影响 sshd 的严格检查。

## 开发

`bash tests/run.sh` 测试 `ai-apt`、`devbox-setup`、密钥、防火墙规则、`shot`、`xshot`（用桩替换 apt 和 Chromium，不需要 root 或 Docker）。镜像本身由 GitHub Actions 构建（`:latest` 和 `:desktop`，只在推送到 main、打标签或手动触发时构建，没有定时任务）。

---

## English

A development container for an AI (and for you): Debian slim + SSH. The model works over SSH as a restricted `ai` account, you use `dev`. **No development tools are baked in**: `tools.conf` says what you want, you install it once, and it survives image rebuilds.

- **Two accounts that do not trust each other**: `dev` (you, sudo) and `ai` (the model, no sudo, only `ai-apt`, which installs Debian packages by exact name). Separate keys, separate home directories.
- **`ai` cannot reach your LAN**: at start, iptables rules keep the `ai` user away from private addresses (LAN, other containers, the host, link-local); the internet works. Exceptions via `AI_ALLOW_CIDRS`. Without `NET_ADMIN` the container **refuses to start** rather than silently running unfenced.
- **`shot <url>`** turns a web page into an image (or PDF, or rendered HTML) with headless Chromium. **`xshot -- command`** runs a windowed program (Wine, Java, Qt, Tk…) on an invisible screen and takes a picture, no desktop needed.
- **Tools come from recipes**: one per line in `tools.conf` (java, go, rust, python, c, tex, texstudio, windows, gui, node, office, utils), installed with `sudo devbox-setup`. Go, Rust and .NET live in `./data/opt`; the list of apt packages is kept in `./data/state` and restored after a rebuild. Your own recipes go in `./my-recipes`.
- **Optional desktop**: the `:desktop` image adds XFCE (VNC + noVNC in the browser); it starts only with `DESKTOP=1`.
- **Persistence is plain host directories** (`./data/...`), no Docker volumes; no `docker.sock`; no scheduled rebuilds; no personal data in the image.

### Quick start

```bash
cp .env.example .env && cp tools.example.conf tools.conf
mkdir -p data/{dev,ai,state,opt,ssh-host,keys}
cp ~/.ssh/id_ed25519.pub data/keys/dev.pub
ssh-keygen -t ed25519 -N '' -f ai_key && mv ai_key.pub data/keys/ai.pub     # a separate key for the AI
docker compose up -d
ssh -p 2222 dev@127.0.0.1 && sudo devbox-setup
```

For **mnemo-plugin**: put both containers on one Docker network and set in the plugin's `.env`: `DEV_SSH_HOST=devbox`, `DEV_SSH_USER=ai`, `DEV_SSH_KEY=<ai_key>`, `DEV_SSH_ROOT=/home/ai/work`, `DEV_INBOX=inbox`.

### Security notes

`ai-apt` accepts exact package names only (no options, paths, URLs, versions, wildcards, no new repositories) and refuses packages that would widen privileges. Package maintainer scripts still run as root, so `ai` can install *any package from the official archive*; delete `config/sudoers-ai` if you do not accept that. `dev` has passwordless sudo (root inside the container); `DEV_SUDO=0` turns it off. `no-new-privileges` must stay off because sudo needs setuid.

### Development

`bash tests/run.sh` exercises `ai-apt`, `devbox-setup`, keys, firewall rules, `shot` and `xshot` with stubs for apt and Chromium (no root, no Docker). Images are built by GitHub Actions on pushes to main, tags and manual runs; there is no schedule. MIT licensed.
