# ports

[English](README.md)

一个小型 [MacPorts](https://www.macports.org/) overlay，只收录官方 ports 树里没有或版本落后的少量
port，其余软件照常用官方树。

本仓库以签名的同步源发布：在 `sources.conf` 里加一行、信任一把公钥就能用，不需要 clone 仓库，也不需要自己跑
`portindex`。

这是非官方项目，与 MacPorts 项目、Docker, Inc. 和 Forgejo 均无关联。

## Ports

| Port | 类型 | 内容 |
| :--- | :--- | :--- |
| `docker` | 覆盖 | 从源码构建的 Docker CLI。不用改 `config.json` 就能找到 MacPorts 安装的 CLI 插件。带手册页和 Bash/Fish/Zsh 补全。 |
| `docker-buildx-plugin` | 覆盖 | Docker 官方的 arm64 Buildx 二进制，作为 CLI 插件安装，另有独立命令 `docker-buildx` 和补全。 |
| `docker-compose-plugin` | 覆盖 | Docker 官方的 arm64 Compose 二进制，作为 CLI 插件安装，另有独立命令 `docker-compose` 和补全。 |
| `docker-sandboxes` | 新增 | Docker Sandboxes（`sbx`），Docker 官方预编译包。在 microVM 里运行 agent，不需要 Docker Engine。仅限 Apple Silicon、macOS 14 及以上。 |
| `forgejo-runner` | 新增 | [Forgejo Actions runner](https://code.forgejo.org/forgejo/runner)，从源码构建（上游只发布 Linux 二进制）。 |
| `forgejo-cli` | 覆盖 | Forgejo 命令行客户端 [`fj`](https://codeberg.org/forgejo-contrib/forgejo-cli)，从源码构建，自带 libgit2。 |

**覆盖**指官方树里有同名 port。MacPorts 使用第一个包含该 port 的源，所以把本源放在前面时，用的是这里的版本。
当前版本见各个 `Portfile`（或运行 `port info <port>`）。

主要面向 Apple Silicon。Intel Mac 也能使用本源，但 Buildx、Compose 和 sbx 只有 arm64 版本，而且所有 port
都没有在 Intel 上测试过。

## 使用同步源

MacPorts 只接受能验证签名的 tarball 源，所以接入分两步。

**1. 信任签名公钥**（只需一次）。公钥从 GitHub 上的本仓库下载，不从镜像下载：

```sh
sudo curl -fsSL -o /opt/local/etc/macports/eyebrowkang-ports.pub \
    https://raw.githubusercontent.com/eyebrowkang/ports/main/publish/keys/eyebrowkang-ports.pub
echo /opt/local/etc/macports/eyebrowkang-ports.pub | sudo tee -a /opt/local/etc/macports/pubkeys.conf
```

**2. 添加源**：在 `/opt/local/etc/macports/sources.conf` 里带 `[default]` 的那一行**上方**单独加一行：

```text
rsync://ports.utlas.de/macports/ports.tar.gz
rsync://rsync.macports.org/macports/release/tarballs/ports.tar.gz [default]
```

`[default]` 留在官方那一行，不要加到这一行。然后同步：

```sh
sudo port sync
port file docker    # .../sources/ports.utlas.de/macports/ports/devel/docker/Portfile
```

之后 `sudo port selfupdate` 和 `sudo port sync` 会把本源和官方源一起更新。

说明：

- **用 HTTPS 代替 rsync。** 如果出站的 TCP 873 端口不通，把这一行换成 `https://ports.utlas.de/ports.tar.gz`。
  MacPorts 2.12.7 在这条路径上有个 bug：非交互运行（脚本、launchd、`-q`）且没加 `-v` 时会报
  `can't read "verboseflag"`。在终端里运行或加 `-v` 没问题；修复会随 MacPorts 2.13.0 发布。rsync 不受影响。
- **HTTPS：第一次同步失败后找不到 port。** 如果第一次同步失败（例如还没信任公钥），MacPorts 之后会一直认为这个源
  已是最新，`port sync` 什么也不做。运行一次 `sudo port -v -f sync` 即可。
- **公钥的信任范围。** tarball 和索引在 GitHub Actions 里签名，私钥作为仓库 secret 保存；镜像服务器上没有密钥，
  也伪造不了文件。`pubkeys.conf` 里的公钥也会用来校验二进制包（本项目不发布二进制包）。信任一个 ports 源本来就等于信任它的
  Portfile（MacPorts 以 root 权限执行它们），所以这把公钥没有扩大信任范围。
- **索引。** 镜像提供 Apple Silicon 上 macOS 11 到 27 的预生成 PortIndex。其他平台上，MacPorts 每次同步后会在本地生成索引，
  这是自动的，只是稍慢一些。
- **更新。** push 到 `main` 后，等发布 workflow 跑完，再过最多五分钟，镜像上就是新内容。
- **地址不要改。** MacPorts 按主机名和路径决定本地存放目录，所以每台机器、任何时候都要用完全相同的这一行。

不再使用时，删掉添加的两行（源和公钥），再运行 `sudo port sync`。已安装的 port 不会被卸载。如果官方树的版本更低，
`port upgrade` 不会降级，需要重装：`sudo port uninstall <port> && sudo port install <port>`。

## 安装 ports

### Docker CLI、Buildx 和 Compose

```sh
sudo port install docker docker-buildx-plugin docker-compose-plugin
docker --version
docker buildx version
docker compose version
docker-buildx version     # 独立命令同样可用
docker-compose version
```

查看版本不需要 daemon。要运行容器，需要一个 Docker daemon，例如 `sudo port install colima && colima start`，
或者用 `export DOCKER_HOST=ssh://user@host` 连接远程引擎。

打过补丁的 `docker` 不需要任何配置，就能找到同一 MacPorts 前缀下安装的插件，以及 `~/.docker/cli-plugins/`
里的插件。如果 `PATH` 里排在前面的是另一个 `docker`，见
[docs/ports/docker.md](docs/ports/docker.md#when-a-plugin-is-not-found)（英文）。

### Docker Sandboxes

```sh
sudo port install docker-sandboxes
sbx version     # 以日常用户运行，不要用 sudo
sbx login
```

升级或卸载前先停止当前用户的 daemon（`sbx daemon stop`）。详见
[docs/ports/docker-sandboxes.md](docs/ports/docker-sandboxes.md)（英文）。

### Forgejo Runner

```sh
sudo port install forgejo-runner    # 从源码构建，构建时会下载 Go 模块
forgejo-runner --version
forgejo-runner generate-config > config.yml
```

以日常用户运行 runner。注册方法和 host 标签的 job 见
[docs/ports/forgejo-runner.md](docs/ports/forgejo-runner.md)（英文）。

### Forgejo CLI

```sh
sudo port install forgejo-cli       # 从源码构建，构建时会下载 crates
fj version
fj -H <forgejo host> auth add-key   # 粘贴在 /user/settings/applications 创建的 token
```

登录、token 的存放位置和 shell 补全见 [docs/ports/forgejo-cli.md](docs/ports/forgejo-cli.md)（英文）。

### 升级

```sh
sbx daemon stop                     # 只在装了 docker-sandboxes 时需要
sudo port selfupdate
sudo port upgrade outdated
```

## 使用本地 clone

想在发布前测试改动，可以把 clone 作为 `file://` 源使用。MacPorts 会降权到无特权的 `macports` 用户读取
Portfile，而新版 macOS 上这个用户进不了家目录，所以要 clone 到 `/Users/Shared`：

```sh
git clone https://github.com/eyebrowkang/ports.git /Users/Shared/ports
chmod -R a+rX /Users/Shared/ports
cd /Users/Shared/ports && portindex
```

然后在 `[default]` 那一行上方加 `file:///Users/Shared/ports`，代替 rsync 那一行。每次改动后都要重新运行
`portindex`。细节和其他做法见 [docs/local-checkout.md](docs/local-checkout.md)（英文）。

## 仓库结构

```text
devel/<port>/      Portfile 及其 files/
publish/           构建、签名、打包同步源（docs/publishing.md）
scripts/           check-upstream.py：对比上游和官方 MacPorts 的版本
tests/             在装有真实 MacPorts base 的 Linux 容器里做打包检查
docs/              各 port 的说明、维护和发布文档
```

文档（英文）：

- [docs/maintenance.md](docs/maintenance.md)：更新、新增、删除 port，以及测试。
- [docs/publishing.md](docs/publishing.md)：同步源怎样构建、签名和镜像。
- [docs/local-checkout.md](docs/local-checkout.md)：把 clone 作为源使用。
- [docs/ports/](docs/ports/)：每个 port 和官方做法的不同之处及原因。

欢迎提 issue 和 pull request。pull request 会在 macOS runner 上生成索引，Portfile 解析失败时检查会报错。

## 许可

本仓库的 Portfile、脚本、测试和文档采用 [MIT 许可](LICENSE)。安装的软件保留各自的许可：Docker CLI、Buildx 和
Compose 是 Apache-2.0，Docker Sandboxes 是专有许可，Forgejo Runner 是 GPL-3.0-or-later，forgejo-cli 是
Apache-2.0 或 MIT。本仓库和同步源只发布配方，软件本身从上游下载。
