# 08 可复现构建与 CI

## 目标

让「同一份配置 + 同一版本」在两台机器上产出可比较的 x86_64 节点镜像，并把构建放进容器与 CI，产物可追溯、可归档、可发布。

## 前置条件

- 已完成 [02-buildroot-config.md](02-buildroot-config.md)，定制通过外部树管理（仓库当前尚未落地外部树，见第 02 章与 [demo/README.md](../demo/README.md)）。
- 熟悉基本的 Docker 与 CI 概念；第 9 节还需要一个 GitHub 仓库与 Actions 使用经验。

## 1. 可复现的要素

| 要素 | 做法 |
| --- | --- |
| Buildroot 版本 | 固定 tag（如 `2025.02.20`），不使用分支 |
| 配置 | defconfig + 外部树全部进 git，`.config` 不进 |
| 包源码 | 固定版本号；依赖 `BR2_DL_DIR` 缓存并记录校验 |
| 宿主环境 | 容器镜像固定基础镜像与依赖版本 |
| 时间戳 | 打开 `BR2_REPRODUCIBLE=y`；它固定 `TZ`/`LANG`/`LC_ALL` 与 `SOURCE_DATE_EPOCH` |
| 产物 | 生成 `sha256sum` 清单与构建信息 |

严格意义上，「可复现」指相同输入产出逐字节相同的产物；实务中先做到「可追溯 + 可重复构建成功」，再逐步逼近字节一致。

## 2. 固定 Buildroot 与下载缓存

```bash
export WORK=~/os-lab
export BR2="$WORK/buildroot-2025.02.20"
export BR2_EXTERNAL="$WORK/br2-external"
export BR2_DL_DIR="$WORK/dl"
```

`BR2_DL_DIR` 是所有包源码的下载缓存，对应 `Build options -> Download dir`，默认 `$(TOPDIR)/dl`。把它放在工作目录外或单独挂载，可以在多次构建与 CI 之间复用，也便于做离线构建。注意两点：

- 同名 shell 环境变量优先于 `.config` 里的值（`BR2_CCACHE_DIR` 同理）。
- `make distclean` 只删源码树内的 `$(TOPDIR)/dl` 与 `.config`；指向树外的 `BR2_DL_DIR` 不会被删，这正是 CI 缓存应放树外的原因。

离线构建时，只要缓存齐全，Buildroot 不会联网：

```bash
make -j"$(nproc)" BR2_DL_DIR="$BR2_DL_DIR"
```

提前一次性取齐所有源码：

```bash
make source
```

在配置中固化：

```text
BR2_DL_DIR="$WORK/dl"
```

或写入 `~/.bashrc` 的 `export BR2_DL_DIR=...`。

## 3. 固定版本与校验

- 每个自建包在 `.mk` 中写死 `*_VERSION`，不使用 `latest`。
- 第三方 tarball 提供哈希：Buildroot 支持包的 `*_SOURCE` 与对应的 `.hash` 文件校验。
- 内核与 U-Boot 使用 `CUSTOM_VERSION_VALUE`，不用默认的「最新」。
- 定期把 `output/images` 的 `sha256sum` 记录到版本发布说明，便于比对。

验证基线 `qemu_x86_64_defconfig`（不是节点目标配置）已打开 `BR2_DOWNLOAD_FORCE_CHECK_HASHES=y`：所有下载（包括自定义版本）都必须有有效 hash。给自定义版本补 hash 放在 `BR2_GLOBAL_PATCH_DIR`（基线为 `board/qemu/patches`），按 `<dir>/<pkg>/<version>/*.hash` 或 `<dir>/<pkg>/*.hash` 放置；没有 hash 时 CI 会直接失败，而不是悄悄跳过校验。

## 4. 容器化构建

以下是不使用 Earthfile 的基线，保留作为等价回退；项目实际采用的容器化构建见第 8 节，CI 见第 9 节。

`Dockerfile`：

```dockerfile
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential git bc rsync wget cpio unzip file \
        bison flex libncurses-dev python3 perl tar gzip bzip2 patch \
        ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
```

构建与运行：

```bash
docker build -t oslab-buildroot:2025.02 .

docker run --rm \
  -v "$WORK:/work" \
  -w /work \
  oslab-buildroot:2025.02 \
  bash -lc 'make -C buildroot-2025.02.20 O=/work/out \
      BR2_EXTERNAL=/work/br2-external my_qemu_defconfig \
    && make -C buildroot-2025.02.20 O=/work/out \
      BR2_EXTERNAL=/work/br2-external -j"$(nproc)"'
```

说明：

- 容器内以 root 运行 Buildroot 会给出警告，构建本身可用；产物属主为 root，宿主机后续操作需要相应权限。想避免可在 `docker run` 里加 `--user "$(id -u):$(id -g)"`，或在宿主修正属主。
- `O=/work/out` 让产物落在宿主可见目录，同时保证构建路径固定：`BR2_REPRODUCIBLE` 只在**相同输出目录**下保证一致，换挂载点等于换了路径，哈希就对不上。
- 需要 KVM 跑 QEMU 时加 `--device /dev/kvm`。
- 想复用编译缓存，可再挂一个 ccache 目录：`-v "$HOME/.buildroot-ccache:/root/.buildroot-ccache"`（容器内 `HOME` 为 `/root`），并打开 `BR2_CCACHE`。

## 5. CI 示例（GitHub Actions，基线）

以下是不使用 Earthfile 的基线工作流，用于对比与回退；本项目采用的构建与发布流程见第 9 节。

```yaml
name: buildroot

on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  build:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v7

      - name: Install dependencies
        run: |
          sudo apt-get update
          sudo apt-get install -y build-essential git bc rsync wget cpio unzip file \
            bison flex libncurses-dev python3 perl tar gzip bzip2 patch

      - name: Cache downloads
        uses: actions/cache@v6
        with:
          path: ~/br-dl
          key: br-dl-2025.02.20-${{ hashFiles('br2-external/configs/**') }}
          restore-keys: br-dl-2025.02.20-

      - name: Fetch Buildroot
        run: |
          wget -q https://buildroot.org/downloads/buildroot-2025.02.20.tar.xz
          tar xf buildroot-2025.02.20.tar.xz

      - name: Build
        run: |
          make -C buildroot-2025.02.20 O="$PWD/out" \
            BR2_EXTERNAL="$PWD/br2-external" BR2_DL_DIR="$HOME/br-dl" \
            my_qemu_defconfig
          make -C buildroot-2025.02.20 O="$PWD/out" \
            BR2_EXTERNAL="$PWD/br2-external" BR2_DL_DIR="$HOME/br-dl" \
            -j"$(nproc)"

      - name: Checksums
        run: |
          cd out/images
          find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' \
            | sort | xargs sha256sum > SHA256SUMS

      - name: Upload artifacts
        uses: actions/upload-artifact@v7
        with:
          name: images
          path: out/images/
```

要点：

- 缓存键包含 defconfig 的哈希，配置变了就重新下载。
- 只归档 `images/`，不归档 `build/`（体积过大）。
- 需要许可证合规时追加 `make legal-info`，产物在 `out/legal-info/`。
- 基线开启了 `BR2_DOWNLOAD_FORCE_CHECK_HASHES`，改动包版本时要同步提交 `.hash`（放 `BR2_GLOBAL_PATCH_DIR`），否则这一步会失败。
- Action 主版本按 2026-11 核对：`checkout@v7`、`cache@v6`、`upload-artifact@v7`、`download-artifact@v8`、`attest-build-provenance@v4`。该工作流只做构建与上传，发布见第 9 节。

## 6. 构建信息与产物归档

建议每次构建记录：

```bash
{
  echo "buildroot: 2025.02.20"
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host: $(uname -a)"
  git -C "$BR2_EXTERNAL" rev-parse HEAD 2>/dev/null || true
} > out/images/BUILD-INFO

sha256sum out/images/* > out/images/SHA256SUMS
```

把 `BUILD-INFO`、`SHA256SUMS` 与镜像一起归档，任何一份产物都能追溯到配置版本与主机信息。

## 7. 关于字节级可复现

打开：

```text
Build options -> Advanced -> [*] Make the build reproducible (experimental)
        BR2_REPRODUCIBLE=y
```

官方 help 把它标注为实验特性，当前实现具体做了这些事：

- 强制 `TZ=UTC`、`LANG=C`、`LC_ALL=C`。
- 设置并导出 `SOURCE_DATE_EPOCH`：环境变量优先；未设置时取 Buildroot 源码树最后一次 git commit 的时间，用官方 tarball 构建（没有 git 信息）时取该版本的发布日期。
- 给除 `host-skeleton`、`host-fakedate` 外的每个包加 `host-fakedate` 依赖，替换构建期时间。
- 打包前把 `output/target` 下所有文件的 mtime 统一 `touch` 到 `SOURCE_DATE_EPOCH`。
- 关闭 xz 的多线程压缩（`-T` 会引入顺序差异）。

它**不会**重写编进二进制里的绝对路径；help 原文明确说明当前实现要求「相同的输出目录」，否则中间文件中的路径可能泄漏到 rootfs。也正因为如此：

- 同机、同一 `O=` 路径重建 → 可以逼近逐字节一致；
- 换机器、换路径、换宿主 gcc/binutils → 先保证「可重复构建成功 + 哈希清单可比较」，再逐项定位差异；
- 包自身不遵守 `SOURCE_DATE_EPOCH` 时仍会有差异（help 中同样注明）。

所以「可重复构建成功」是基本要求，「逐字节一致」是持续改进目标。发布时以哈希比对为准，发现差异先定位到具体文件。

## 8. Earthfile（EarthBuild）构建与选型

> 选型结论：本项目采用 **EarthBuild（社区版）** 作为容器化构建与 CI 编排层，Dockerfile 保留为等价回退。下面的命令未在本机实跑，版本与状态核对时间为 2026-11。

### 8.1 是什么

Earthfile 是 Earthly 提出的构建描述文件，文件名固定为 `Earthfile`，语法介于 Dockerfile 与 Makefile 之间：

- 一个 Earthfile 由若干 target 组成，每个 target 在容器内执行一组步骤。
- target 之间通过 `FROM`、`COPY`、`BUILD` 显式引用，形成 DAG；互不依赖的 target 自动并行。
- 构建在 BuildKit 上执行；`earth` CLI 默认启动名为 `earth-buildkitd` 的本地容器作为守护进程。
- 产物分两类：镜像用 `SAVE IMAGE`，文件用 `SAVE ARTIFACT`；只有 `AS LOCAL` 才会写回宿主机。

与本系列相关的常用指令：

| 指令 | 作用 |
| --- | --- |
| `VERSION 0.8` | 必填，必须是文件第一条命令 |
| `FROM` | 基础镜像，或另一个 target 的镜像 |
| `COPY` | 从构建上下文或别的 target 的 artifact 复制文件 |
| `RUN` | 容器内执行命令；支持 `--secret`、`--mount`、`--network=none`、`--push` |
| `CACHE` | 把目录挂成跨构建保留的缓存，例如 `BR2_DL_DIR` |
| `SAVE ARTIFACT ... AS LOCAL` | 把文件或目录导出到宿主机 |
| `BUILD` | 显式构建另一个 target，并触发它的本地输出与 push |
| `LOCALLY` | 在宿主机而非容器内执行，仅用于少量宿主相关步骤 |

与 Dockerfile 的差异（容易踩坑）：

- 不支持 `FROM ... AS ...`，多阶段构建要拆成多个 target。
- 不支持 `ADD`、`SHELL`、`ONBUILD`。
- 只有被 `BUILD` 链连接的 target 才会执行 `AS LOCAL` 输出；仅用 `FROM`、`COPY` 引用不会触发输出。
- `CACHE` 目录不参与缓存键计算；缓存为空时会重新下载。
- `ARG` 的作用域只在当前 target 内，从声明位置往后生效；跨 target 共用要加 `--global`，或在各自 target 里重复声明。

### 8.2 项目现状

Earthly 已经不是活跃演进的项目，核对结果如下：

| 项目 | 状态 |
| --- | --- |
| Earthly 原项目 | 2025-04-16 宣布停止活跃维护，只做关键 bug 修复，不再接受 PR |
| Earthly Cloud / Satellites | 2025-07-16 已停止服务 |
| 社区 fork EarthBuild | 活跃维护；最新版本 `v0.8.20`（2026-11-26） |
| CLI 名称 | fork 后二进制改名为 `earth`，命令示例不再是 `earthly` |
| 配置与环境变量 | 配置目录 `~/.earth`；环境变量 `EARTH_*`，旧的 `EARTHLY_*` 在 v0.8.x 兼容但告警，v0.9 移除 |
| 安装渠道 | 旧的 `pkg.earthly.dev` apt/rpm 源已下线；当前用官方安装脚本、二进制或 Homebrew |
| 许可证 | MPL-2.0 |

结论：

- 本项目采用 **EarthBuild fork**，锁定 `v0.8.20`，并记录二进制校验和。
- 不依赖任何 Cloud、Satellite、cloud secrets、`account`、`org` 等已移除能力；远程缓存只用自建 `earthbuild/buildkitd`。
- Dagger 仅作为对比选项，不采用：它 1.0 已用自研引擎替换 BuildKit，需要写 SDK 模块重写构建定义，且核心远程能力依赖商业 Cloud。

### 8.3 在这套流程里的位置

Earthfile 替代的是「容器化构建的编排层」，即第 4 节的 `docker build` + `docker run`，以及第 5、9 节 CI 里的步骤拼装；它不替代 Buildroot，也不替代 CI 平台本身。

| 现有做法（本章前文） | Earthfile 对应 |
| --- | --- |
| `Dockerfile` 固定宿主依赖 | `base` target + 固定 digest 的基础镜像 |
| `docker run ... make ...` | `build` target 里的 `RUN make ...` |
| `actions/cache` 缓存 `~/br-dl` | `CACHE` 挂载 `BR2_DL_DIR`，CI 侧配合远端 BuildKit |
| `upload-artifact` 归档 `out/images` | `SAVE ARTIFACT ... AS LOCAL` + `earth --ci --output` |
| 本地一键构建脚本 | `earth +build` |
| 多个 defconfig 各写一套命令 | 同一个 target 用 `ARG` 参数化，`BUILD` 并行调用 |

适用场景：

- 本地与 CI 想共用同一份构建定义，不想维护 Dockerfile + YAML 两套步骤。
- 需要按 target 粒度复用中间产物，例如内核、rootfs、镜像分阶段。
- 多种配置或架构需要并行构建，且希望缓存自动复用。

采用前要接受的代价：

- 相比直接跑 Dockerfile，多了一层 Earthfile 抽象；本项目接受，是为了让本地与 CI 共用同一份构建定义。
- 没有商业支持与 SLA，只能靠锁定版本、自建验证和社区渠道。
- 不保证字节级可复现：它只解决环境与缓存，不解决 Buildroot 内部的时间戳与工具链差异。

### 8.4 项目基线 Earthfile

以下 Earthfile 是项目采用的基线，把本章第 4、5 节的做法收敛成一个 `+build` target。可运行的分层示例在 [demo/](../demo/)，把 `kernel`、`initrd`、`rootfs`、`images` 拆成独立 Earthfile。基础镜像 digest 与 Buildroot tarball 的 sha256 需要替换成你自己核实的值（见 [01-buildroot-basics.md](01-buildroot-basics.md)），不要照抄占位符。

```dockerfile
VERSION 0.8

base:
    FROM ubuntu:24.04@sha256:<替换为固定的镜像 digest>
    ENV DEBIAN_FRONTEND=noninteractive
    RUN apt-get update && apt-get install -y --no-install-recommends \
            build-essential git bc rsync wget cpio unzip file \
            bison flex libncurses-dev python3 perl tar gzip bzip2 patch \
            ca-certificates \
        && rm -rf /var/lib/apt/lists/*
    WORKDIR /work

build:
    FROM +base
    ARG BR2_VERSION=2025.02.20
    ARG BR2_TARBALL_SHA256=<替换为 01 章记录的 sha256>
    ARG DEFCONFIG=my_qemu_defconfig
    COPY ./br2-external ./br2-external
    RUN wget -q "https://buildroot.org/downloads/buildroot-${BR2_VERSION}.tar.xz" \
        && echo "${BR2_TARBALL_SHA256}  buildroot-${BR2_VERSION}.tar.xz" | sha256sum -c - \
        && tar xf "buildroot-${BR2_VERSION}.tar.xz"
    CACHE --id buildroot-dl /work/dl
    RUN make -C "buildroot-${BR2_VERSION}" O=/work/out \
            BR2_EXTERNAL=/work/br2-external BR2_DL_DIR=/work/dl \
            "${DEFCONFIG}" \
        && make -C "buildroot-${BR2_VERSION}" O=/work/out \
            BR2_EXTERNAL=/work/br2-external BR2_DL_DIR=/work/dl \
            -j"$(nproc)"
    RUN { \
            echo "buildroot: ${BR2_VERSION}"; \
            echo "defconfig: ${DEFCONFIG}"; \
            echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"; \
            echo "host: $(uname -a)"; \
            git -C /work/br2-external rev-parse HEAD 2>/dev/null || true; \
        } > /work/out/images/BUILD-INFO \
        && cd /work/out/images && sha256sum * > SHA256SUMS
    SAVE ARTIFACT /work/out/images AS LOCAL out/images
```

使用：

```bash
earth +build
earth +build --DEFCONFIG=qemu_aarch64_virt_defconfig
```

说明：

- `CACHE` 只保存下载缓存，不进入镜像层，也不参与缓存键。换 defconfig 不会清空 `dl`。
- `SAVE ARTIFACT` 导出的是目录，会整体替换宿主机上的 `out/images`；需要保留上一次结果时先改名。
- 一个 `RUN` 是一层缓存。整段 `make` 放在同一个 `RUN` 里，配置或外部树一变，整个编译重新执行；想做到更细的增量，需要拆成多个 target 并用 `COPY` 传递中间产物，代价是 Earthfile 复杂度上升。
- `SAVE ARTIFACT` 默认会把导出文件的 mtime 统一化（`--keep-ts` 可关闭）；这只影响导出物，不改变 rootfs 镜像内部文件的时间戳。
- `--platform` 选的是构建容器所在平台。Buildroot 的 aarch64 / RISC-V 目标是交叉编译产物，应换 defconfig，不要用 `--platform=linux/arm64` 去模拟整个构建：既慢，也和产物架构没有关系。

### 8.5 与可复现 CI 的衔接

分工要说清楚：**Earthfile 负责环境一致与缓存，Buildroot 负责产物一致。**

| 可复现要素 | 在 Earthfile 里怎么落 |
| --- | --- |
| 宿主工具版本 | `FROM ubuntu:24.04@sha256:...` 固定 digest，而不是 tag |
| Buildroot 版本 | `ARG BR2_VERSION=2025.02.20`，tarball 下载后校验 sha256 |
| 配置 | `COPY ./br2-external`，内容与 git commit 一起决定缓存键 |
| 包源码 | `CACHE` 挂 `BR2_DL_DIR`；`.hash` 校验仍由 Buildroot 执行 |
| 时间戳 | 仍由 `BR2_REPRODUCIBLE=y` 处理；不要在 Earthfile 里传入随构建变化的 `SOURCE_DATE_EPOCH` |
| 产物清单 | target 内生成 `BUILD-INFO` 与 `SHA256SUMS`，随 artifact 一起导出 |

Earthfile 不能自动带来的：

- 字节级一致。容器只固定了宿主侧工具；Buildroot 自己编出的工具链、包内嵌路径、文件系统遍历顺序仍可能导致差异。
- 上游 tarball 的长期可用性。`CACHE` 是共享目录，不是不可变快照；上游换文件时靠 Buildroot 的 `.hash` 报错。要更稳，把 `dl/` 纳入版本控制或使用内部镜像，并用 `COPY` 作为输入。
- 缓存正确性证明。BuildKit 命中缓存时不会重新执行命令；要验证可复现，必须显式绕过缓存。

建议的复现审计方式：

```bash
earth --no-cache +build
cp out/images/SHA256SUMS /tmp/SHA256SUMS.run1
earth --no-cache +build
diff -u /tmp/SHA256SUMS.run1 out/images/SHA256SUMS
```

两次都绕过缓存，差异才反映真实的不确定性；只跑一次 `--no-cache` 再和缓存结果比，无法区分「缓存复用」和「产物一致」。

CI 侧（GitHub Actions）可以保持第 5 节的结构，只把构建步骤换成 Earthfile：

```yaml
      - uses: earthbuild/actions-setup@<固定到发布页给出的 commit>
        with:
          version: v0.8.20

      - uses: actions/checkout@v7

      - name: Build
        run: earth --ci --output +build

      - uses: actions/upload-artifact@v7
        with:
          name: images
          path: out/images/
```

要点：

- `--ci` 在 target 模式下等价于 `--no-output --strict`，默认不写本地文件；要拿到 `AS LOCAL` 产物必须加 `--output`，或改用 `--artifact` 形式。
- GitHub 托管的 runner 是一次性的，本地 BuildKit 缓存不会跨 job 保留。需要跨 job 复用时，自建 `earthbuild/buildkitd` 并用 `earth --buildkit-host tcp://<host>:8372 +build` 连接；不要使用已下线的 Satellite。
- 远端 BuildKit 等于一台可远程执行任意代码的机器，生产环境应启用 mTLS，不要直接暴露在公网。
- 归档仍然只放 `images/`，不传 `build/`。

### 8.6 替代方案对比

| 方案 | 维护状态 | 与本章现有做法的关系 | 主要代价 |
| --- | --- | --- | --- |
| 现有 Dockerfile + GitHub Actions | 稳定 | 保留为等价回退（第 4、5 节） | 构建步骤分散在 Dockerfile 与 YAML；缓存要自己配 |
| EarthBuild（Earthfile） | 社区活跃（v0.8.20，2026-11） | **本项目采用**：替换容器编排层，Buildroot 不变 | 无商业支持；CLI 与环境变量已改名；生态较小 |
| Dagger | 活跃（1.0 beta，2026-10） | 不采用：自研 DAG 引擎，用 Dagger Functions 描述 | 不是 Earthfile 兼容实现，需要写 SDK 代码重写；1.0 有 breaking change |
| BuildKit + Makefile | 稳定 | 不采用：直接调用 `buildctl`，不引入 DSL | 并行、缓存、产物导出都要自己编排 |
| Nix | 活跃 | 不采用：与 [07-alternatives.md](07-alternatives.md) 的 NixOS 路线同源 | 与 Buildroot 集成成本高，学习曲线陡 |

选型结论（本项目）：

1. **采用 EarthBuild（Earthfile）**，锁定 `v0.8.20`，记录二进制与 CI action 版本的校验值；不跟随 `main`。
2. **Dockerfile 保留为等价回退**：Earthfile 不可用时仍可按第 4 节构建；两边的依赖列表与 Buildroot 版本必须同步。
3. **不采用 Dagger**：1.0 仍是 beta，需要 SDK 重写，远程能力依赖商业 Cloud，和本项目「低改动、自托管」的目标不一致。
4. **字节级可复现仍由 Buildroot 侧完成**：见本章第 7 节；编排工具不能替代 `BR2_REPRODUCIBLE`、固定版本与哈希校验。

### 8.7 EarthBuild 与 Dagger 的区别

两者都解决「把构建放进容器、按 DAG 复用缓存」，但抽象层级不同：EarthBuild 是构建 DSL，Dagger 是可编程 CI 平台。

| 维度 | EarthBuild | Dagger |
| --- | --- | --- |
| 定位 | 容器化构建 DSL，用 Earthfile 描述 target 与产物 | 可编程 CI/构建引擎，用模块与函数编排构建、测试、环境 |
| 抽象层级 | 低，接近 Dockerfile + Makefile，可直接 `RUN make` | 高，类型化 artifact / function / workspace，能感知测试 |
| 定义方式 | 单个 `Earthfile`，`VERSION 0.8` | `dagger.toml` + Go/Python/TypeScript 等 SDK 模块 |
| 执行引擎 | BuildKit | 自研 DAG 引擎（v0.21 起替换 BuildKit，Project Theseus） |
| 缓存 | 层缓存 + `CACHE` 挂载；跨 job 需自建 buildkitd | 内容寻址与等价类缓存；可本地或 remote engine，Cloud 提供共享缓存 |
| CI 集成 | 任意 CI 里执行 `earth`；官方提供 GitHub Action | 任意 CI 里执行 `dagger`；Cloud 可直接接 GitHub check，不需要 workflow |
| 测试能力 | 构建为主，测试靠自己写 `RUN` | 1.0 提供 test-native CI、测试级报告、`dagger shell` |
| 生态 | 复用 Earthfile 与远程 target，生态较小 | 官方 modules、Daggerverse、Cloud，生态更大 |
| 维护与支持 | 社区 fork，无商业支持，`v0.8.x` 稳定线 | 公司维护，1.0 beta，Cloud 为商业服务 |
| 许可 | MPL-2.0 | Apache-2.0 |
| 迁移成本 | Earthly 用户近乎平移：改 CLI 名与环境变量 | Earthfile 不能复用，需要重写为模块 |

本项目已经选择 EarthBuild：

- Buildroot 由 `make` 与 shell 驱动，Earthfile 的 `RUN make` 映射最直接，改动最小。
- 发布继续走 GitHub Actions 时，EarthBuild 只是构建步骤里多一个 `earth` 调用，不需要改发布 job 的结构。
- Dagger 需要写 SDK 模块把 `make` 包起来，构建本身不会更快；它的优势在测试编排与远程执行，超出本项目当前需求。
- 两者都只负责编排与环境，字节级可复现仍由 Buildroot 侧保证。

### 8.8 本节验证清单

- [ ] `earth --version` 与锁定的 EarthBuild 版本一致，二进制校验和与发布页一致
- [ ] `earth +build` 能产出 `out/images`，`BUILD-INFO` 与 `SHA256SUMS` 齐全
- [ ] 第二次 `earth +build` 命中缓存，且 `BR2_DL_DIR` 不重复下载
- [ ] `earth --no-cache +build` 连续两次的 `SHA256SUMS` 可比较，差异有解释
- [ ] CI 中 `earth --ci --output +build` 能上传 artifact
- [ ] 配置里没有 `satellite`、`cloud`、`account`、`EARTHLY_*` 等已移除依赖

### 8.9 参考

- Earthly 停止维护公告：<https://earthly.dev/blog/shutting-down-earthfiles-cloud/>
- EarthBuild 仓库：<https://github.com/EarthBuild/earthbuild>
- Earthfile 参考：<https://docs.earthbuild.dev/docs/earthfile>
- 从 Earthly 迁移：<https://docs.earthbuild.dev/migrating-from-earthly>
- EarthBuild GitHub Actions 集成：<https://docs.earthbuild.dev/ci-integration/vendor-specific-guides/gh-actions-integration>
- Dagger 1.0 beta：<https://dagger.io/blog/dagger-10-beta/>
- Dagger 替换 BuildKit（Project Theseus）：<https://dagger.io/changelog/theseus>

## 9. 用 GitHub Actions 发布

> 本节工作流未在本机实跑，Action 主版本与 `gh` 参数按 2026-11 核对；首次落地时先在一个测试 tag 上跑通，再用于正式发布。

### 9.1 设计原则

发布流水线拆成两段，构建与发布解耦：

- **build job**：用 EarthBuild 按矩阵构建各 defconfig，产出镜像、`BUILD-INFO`、`SHA256SUMS`，打包成带目标名的 tarball 后上传为 workflow artifact。
- **release job**：只下载 artifact，重新校验 `SHA256SUMS`，生成构建来源证明，创建 **draft** Release；人工确认后再发布。

这样做的原因：

- 发布不重新构建，保证「发布出去的产物」就是「校验过的产物」。
- release job 不需要 Buildroot 依赖，权限可以只收窄到该 job 的 `contents: write`。
- 先落 draft，校验通过再点发布；失败可以删掉重来，不影响 tag。

### 9.2 触发、权限与前置

| 项 | 取值 |
| --- | --- |
| 触发 | `push` tag `v*`；`workflow_dispatch` 用于补发 |
| 默认权限 | `contents: read` |
| release job 权限 | `contents: write`、`id-token: write`、`attestations: write` |
| 环境保护 | `environment: release`，可配置 required reviewers |
| 并发 | 同一 tag 不取消进行中的发布 |

两个容易忽略的点：

- tag 触发的 workflow 使用 **tag 指向的那个 commit 里的 workflow 文件**。tag 打在还没有 release workflow 的旧 commit 上不会触发，只能用 `workflow_dispatch` 补发。
- 用 `GITHUB_TOKEN` 创建的 tag 不会触发新的 workflow（防止递归）；打 tag 要用有权限的人或独立的发布 token。

### 9.3 完整工作流

```yaml
name: release

on:
  push:
    tags: ['v*']
  workflow_dispatch:
    inputs:
      tag:
        description: '已存在的 tag，例如 v0.0.1'
        required: true
        type: string

permissions:
  contents: read

concurrency:
  group: release-${{ github.event_name == 'workflow_dispatch' && inputs.tag || github.ref_name }}
  cancel-in-progress: false

jobs:
  build:
    runs-on: ubuntu-24.04
    strategy:
      fail-fast: false
      matrix:
        include:
          - defconfig: my_qemu_defconfig
            name: qemu-x86_64
          - defconfig: qemu_aarch64_virt_defconfig
            name: qemu-aarch64
    env:
      TAG: ${{ github.event_name == 'workflow_dispatch' && inputs.tag || github.ref_name }}
    steps:
      - uses: actions/checkout@v7

      - uses: earthbuild/actions-setup@v2.2.0
        with:
          version: v0.8.20

      - name: Build
        run: earth --ci --output +build --DEFCONFIG=${{ matrix.defconfig }}

      - name: Record provenance
        run: |
          set -euo pipefail
          {
            echo "repo: ${{ github.repository }}@${{ github.sha }}"
            echo "run: ${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}"
          } >> out/images/BUILD-INFO
          cd out/images
          find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' \
            | sort | xargs sha256sum > SHA256SUMS

      - name: Package
        run: |
          set -euo pipefail
          mkdir -p dist
          tar -C out/images -czf "dist/oslab-${TAG}-${{ matrix.name }}.tar.gz" .
          (cd dist && sha256sum oslab-*.tar.gz > SHA256SUMS)

      - uses: actions/upload-artifact@v7
        with:
          name: images-${{ matrix.name }}
          path: dist/
          if-no-files-found: error
          retention-days: 14

  release:
    needs: build
    runs-on: ubuntu-24.04
    environment: release
    permissions:
      contents: write
      id-token: write
      attestations: write
    env:
      TAG: ${{ github.event_name == 'workflow_dispatch' && inputs.tag || github.ref_name }}
    steps:
      - uses: actions/download-artifact@v8
        with:
          pattern: images-*
          path: dist

      - name: Merge and verify
        run: |
          set -euo pipefail
          mkdir -p release
          cp dist/images-*/*.tar.gz release/
          cat dist/images-*/SHA256SUMS > release/SHA256SUMS
          (cd release && sha256sum -c SHA256SUMS)

      - name: Attest build provenance
        uses: actions/attest-build-provenance@v4
        with:
          subject-path: 'release/*.tar.gz'

      - name: Create draft release
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          gh release create "$TAG" \
            --verify-tag \
            --draft \
            --generate-notes \
            release/*.tar.gz release/SHA256SUMS
```

### 9.4 设计说明

- **矩阵产物的唯一命名**：GitHub Release 的 asset 名不能重复，所以每个矩阵任务打一个带 `name` 的 tarball，而不是把 `bzImage`、`rootfs.ext2` 直接上传到同一个 Release。
- **为什么用 tar 而不是直接传 images**：`upload-artifact` 以 zip 保存，不保留 Unix 权限；需要保留可执行位或符号链接时，tar 更稳。
- **draft 而非直接发布**：release job 只负责生成可信的 draft，发布动作留给人工或 protected environment，避免一个 tag 推送直接对外。
- **构建来源证明**：`actions/attest-build-provenance@v4` 为每个 tarball 生成 attestation，绑定产物摘要、仓库、commit 与 workflow 身份。校验方式：

  ```bash
  gh attestation verify oslab-v0.0.1-qemu-x86_64.tar.gz --repo <owner>/<repo>
  ```

- **`SHA256SUMS` 只解决传输损坏**，不解决篡改；要与 attestation 或签名一起使用才有发布意义。
- **tarball 不是字节可复现的**：`BUILD-INFO` 里有构建时间，因此同一个 commit 两次打包的 tarball 哈希会不同。要比较可复现性，比较 `SHA256SUMS` 里的镜像哈希，而不是 tarball 哈希。
- **元数据分两段写**：Earthfile 负责 Buildroot 版本、defconfig、构建时间与外部树 commit；workflow 再追加 repo 与 run 链接，然后重算 `SHA256SUMS`。不要把 commit sha 作为 `ARG` 传进 Earthfile，否则每次提交都会让整层缓存失效。
- **Action 固定版本**：`earthbuild/actions-setup@v2.2.0` 是当前写法，正式仓库应再固定到该 release 的 commit SHA，避免 tag 被移动。

### 9.5 EarthBuild 的缓存与远端 BuildKit

- Earthfile 的 `CACHE` 卷在 buildkitd 里，GitHub 托管 runner 是一次性的，不会跨 job 保留。
- 需要跨矩阵、跨 job 复用缓存时，自建 `earthbuild/buildkitd`，通过 `EARTH_BUILDKIT_HOST` 或 `--buildkit-host tcp://<host>:8372` 连接；生产启用 mTLS，不要暴露公网。
- 不建远端也可以，代价是每次 release 都重新下载 Buildroot tarball 与包源码；缓存只在同一个 job 内生效。
- 如果坚持用 GitHub 缓存，需要把 `BR2_DL_DIR` 改到工作区（例如 `./dl`）并用 `COPY` 或挂载接入，不能继续依赖 `/work/dl` 的 `CACHE` 挂载；两种方式选一种，不要混用后假设缓存生效。

### 9.6 发布检查清单

- [ ] tag 名与 `BUILD-INFO` 中的版本一致
- [ ] `BUILD-INFO` 同时包含 Buildroot 版本、defconfig、外部树 commit、repo 与 run 链接
- [ ] 本地与 CI 使用的 EarthBuild 版本一致（当前 `v0.8.20`）
- [ ] 矩阵中每个目标都有对应的 tarball，没有漏传
- [ ] 下载后 `sha256sum -c SHA256SUMS` 通过
- [ ] `gh attestation verify` 能验证 tarball 与仓库、commit 的绑定
- [ ] draft Release 的说明包含 Buildroot 版本、外部树 commit、defconfig 列表
- [ ] 需要许可证合规时，`legal-info` 一并归档
- [ ] 人工确认后才把 draft 发布，发布后不再覆盖同名 asset

### 9.7 参考

- GitHub Actions 工作流语法：<https://docs.github.com/en/actions/reference/workflow-syntax-for-github-actions>
- 构建来源证明（artifact attestations）：<https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations>
- `gh release create`：<https://cli.github.com/manual/gh_release_create>

## 10. 验证清单

- [ ] 全新目录中用同一 defconfig 能构建成功
- [ ] `BR2_DL_DIR` 生效，第二次构建不重复下载
- [ ] 容器内构建成功，产物出现在宿主 `out/images/`
- [ ] CI 能产出 artifact 并附带 `SHA256SUMS`
- [ ] `BUILD-INFO` 记录了 Buildroot 版本与外部树 commit
- [ ] 两次构建的 `images/` 清单可比较，差异有解释
- [ ] 开启 `BR2_REPRODUCIBLE` 后，同一 `O=` 路径重建两次的镜像哈希一致
- [ ] 改动过版本的包在 `BR2_GLOBAL_PATCH_DIR` 下有对应 `.hash`，强制校验能通过
- [ ] 本地 `earth +build` 与 CI 的 `earth --ci --output +build` 使用同一 EarthBuild 版本与基础镜像 digest，产物清单一致

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| CI 每次全量下载 | 缓存未命中：基线 workflow 看 `hashFiles`，EarthBuild 看 buildkitd 缓存 | 基线检查缓存键；EarthBuild 配远端 BuildKit |
| 容器内构建产物权限异常 | 以 root 构建 | 在宿主用相同 UID 修正权限，或接受该限制 |
| 两次构建哈希不同 | 时间戳、宿主工具版本、路径差异 | 打开 `BR2_REPRODUCIBLE`，固定容器镜像，并保持相同 `O=` 路径 |
| 开启 `BR2_REPRODUCIBLE` 后仍不一致 | 换了输出目录或宿主工具链 | 该选项只保证相同输出目录下的可复现；固定容器内路径与基础镜像 |
| CI 里 `earth` 拉不到 buildkitd | Docker Hub 限流或 runner 网络受限 | 预拉 `earthbuild/buildkitd`，或配置自建远端 BuildKit |
| 本地与 CI 的 `earth` 版本不同 | setup action 只写了浮动 tag | 同时固定 action commit 与 `version: v0.8.20` |
| 自定义包版本后构建报 hash 缺失 | `BR2_DOWNLOAD_FORCE_CHECK_HASHES=y` 强制校验所有下载 | 在 `BR2_GLOBAL_PATCH_DIR` 下补 `.hash`，不要关校验 |
| `BR2_DL_DIR` 不生效 | 环境变量未 `export`，或与 `.config` 中的值不一致 | `export BR2_DL_DIR=...`；环境变量优先于 `.config` |
| 离线构建失败 | 缓存缺包 | 联网跑一次，或提前 `make source` 下载全部源码 |
| `earth: command not found` | 装的仍是旧 `earthly`，或二进制不在 PATH | 用 EarthBuild 安装脚本，确认命令名为 `earth` |
| `earth --ci` 后没有产物 | `--ci` 默认 `--no-output` | 加 `--output`，或改用 `--artifact` 形式 |
| `earth` 启动 BuildKit 失败 | Docker/Podman 未运行或权限不足 | 先确认 `docker info` 正常，再执行 `earth bootstrap` |
| Earthfile 中变量为空 | `ARG` 只在声明它的 target 内生效 | 在使用的 target 内声明，或改用 `ARG --global` |
| 推送 tag 后 release 没触发 | tag 指向的 commit 里没有 release workflow，或被 tag 保护规则拦住 | 用 `workflow_dispatch` 补发；确认 workflow 已在默认分支 |
| release job 报 403 | job 没有 `contents: write` | 在 release job 上单独声明权限，不要只写在顶层 |
| Release asset 重名 | 矩阵产物直接上传同名文件 | 每个目标打包成带目标名的 tarball |
| `sha256sum -c` 失败 | artifact 下载损坏，或校验文件与文件集不一致 | 重新下载；校验文件只覆盖实际要发布的文件 |

## 版本升级影响

- 升级 Buildroot 后，缓存键与容器镜像 tag 同步更新。
- `BR2_REPRODUCIBLE` 仍是实验特性，行为与支持范围逐版本变化（当前实现依赖 `host-fakedate`、`SOURCE_DATE_EPOCH` 与单线程 xz 压缩）；升级后以该版本 `Build options -> Advanced` 的 help 为准。
- CI 的基础镜像（`ubuntu:24.04`）应显式固定，避免 runner 环境漂移。
- 项目采用 Earthfile：基础镜像 digest、Buildroot 版本与 EarthBuild 版本三者要一起升级；CI 的 `earthbuild/actions-setup` 与 `version` 也要同步。EarthBuild v0.9 计划移除 `earthly` 命令别名与 `EARTHLY_*` 环境变量。
- Dagger 不在本项目技术栈内；若未来重新评估，注意其 1.0 仍处于 beta，且需要 SDK 重写。
- 发布工作流用到的 Action 主版本需定期升级（本文按 2026-11 核对：`checkout@v7`、`cache@v6`、`upload-artifact@v7`、`download-artifact@v8`、`attest-build-provenance@v4`）；主要动因是 Node runtime 弃用与 attestation API 变化。
- `gh release` 的可用参数以 runner 自带的 `gh` 版本为准；升级 runner 镜像后先跑一次 dry-run 验证。
