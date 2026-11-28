# 08 可复现构建与 CI

## 目标

让「同一份配置 + 同一版本」在两台机器上产出可比较的结果，并把构建放进容器与 CI，产物可追溯、可归档。

## 前置条件

- 已完成 [02-buildroot-config.md](02-buildroot-config.md)，所有定制都在外部树中。
- 熟悉基本的 Docker 与 CI 概念。

## 1. 可复现的要素

| 要素 | 做法 |
| --- | --- |
| Buildroot 版本 | 固定 tag（如 `2025.02.20`），不使用分支 |
| 配置 | defconfig + 外部树全部进 git，`.config` 不进 |
| 包源码 | 固定版本号；依赖 `BR2_DL_DIR` 缓存并记录校验 |
| 宿主环境 | 容器镜像固定基础镜像与依赖版本 |
| 时间戳 | 打开 `BR2_REPRODUCIBLE=y`，统一 `SOURCE_DATE_EPOCH` |
| 产物 | 生成 `sha256sum` 清单与构建信息 |

严格意义上，「可复现」指相同输入产出逐字节相同的产物；实务中先做到「可追溯 + 可重复构建成功」，再逐步逼近字节一致。

## 2. 固定 Buildroot 与下载缓存

```bash
export WORK=~/os-lab
export BR2="$WORK/buildroot-2025.02.20"
export BR2_EXTERNAL="$WORK/br2-external"
export BR2_DL_DIR="$WORK/dl"
```

`BR2_DL_DIR` 是所有包源码的下载缓存。把它放在工作目录外或单独挂载，可以在多次构建与 CI 之间复用，也便于做离线构建。

离线构建时，只要缓存齐全，Buildroot 不会联网：

```bash
make -j"$(nproc)" BR2_DL_DIR="$BR2_DL_DIR"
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

## 4. 容器化构建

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

- 容器内以 root 运行 Buildroot 会给出警告，构建本身可用；产物属主为 root，宿主机后续操作需要相应权限。
- `O=/work/out` 让产物落在宿主可见目录。
- 需要 KVM 跑 QEMU 时加 `--device /dev/kvm`。

## 5. CI 示例（GitHub Actions）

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
      - uses: actions/checkout@v4

      - name: Install dependencies
        run: |
          sudo apt-get update
          sudo apt-get install -y build-essential git bc rsync wget cpio unzip file \
            bison flex libncurses-dev python3 perl tar gzip bzip2 patch

      - name: Cache downloads
        uses: actions/cache@v4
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
        run: sha256sum out/images/* | tee out/images/SHA256SUMS

      - name: Upload artifacts
        uses: actions/upload-artifact@v4
        with:
          name: images
          path: out/images/
```

要点：

- 缓存键包含 defconfig 的哈希，配置变了就重新下载。
- 只归档 `images/`，不归档 `build/`（体积过大）。
- 需要许可证合规时追加 `make legal-info`，产物在 `out/legal-info/`。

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
Build options -> [*] Make the build reproducible (BR2_REPRODUCIBLE)
```

它会设置 `SOURCE_DATE_EPOCH`，去掉部分时间戳与构建路径。但以下因素仍可能导致差异：

- 不同版本的宿主 gcc / binutils 生成的产物不同。
- 某些包编译时嵌入绝对路径或时间戳。
- 文件系统遍历顺序影响镜像内文件顺序。

所以「可重复构建成功」是基本要求，「逐字节一致」是持续改进目标。发布时以哈希比对为准，发现差异先定位到具体文件。

## 8. 验证清单

- [ ] 全新目录中用同一 defconfig 能构建成功
- [ ] `BR2_DL_DIR` 生效，第二次构建不重复下载
- [ ] 容器内构建成功，产物出现在宿主 `out/images/`
- [ ] CI 能产出 artifact 并附带 `SHA256SUMS`
- [ ] `BUILD-INFO` 记录了 Buildroot 版本与外部树 commit
- [ ] 两次构建的 `images/` 清单可比较，差异有解释

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| CI 每次全量下载 | 缓存键变化或缓存未命中 | 检查 `hashFiles` 路径与 `restore-keys` |
| 容器内构建产物权限异常 | 以 root 构建 | 在宿主用相同 UID 修正权限，或接受该限制 |
| 两次构建哈希不同 | 时间戳、宿主工具版本、路径差异 | 打开 `BR2_REPRODUCIBLE`，固定容器镜像 |
| `BR2_DL_DIR` 不生效 | 只写在命令行，某些子 make 未继承 | 写入配置或 `export` 环境变量 |
| 离线构建失败 | 缓存缺包 | 联网跑一次，或提前 `make source` 下载全部源码 |

## 版本升级影响

- 升级 Buildroot 后，缓存键与容器镜像 tag 同步更新。
- 新版本可能改变 `BR2_REPRODUCIBLE` 的行为与支持范围，以该版本手册为准。
- CI 的基础镜像（`ubuntu:24.04`）应显式固定，避免 runner 环境漂移。
