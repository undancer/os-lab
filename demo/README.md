# EarthBuild + Buildroot 分层构建 Demo

用 EarthBuild（Earthfile）演示同仓分层：`buildroot`、`kernel`、`initrd`、`rootfs`、`images` 各自有独立构建入口和产物，模块之间只通过产物契约交互。

本目录是构建管线的最小验证，不是最终的节点 OS：配置用的是 Buildroot 官方 `qemu_x86_64_defconfig`，只作为验证基线，不代表项目目标平台（x86_64 服务器节点）的最终配置。节点镜像还需要分区表、bootloader、A/B 与更新代理，这些尚未实现，规划见 [../docs/05-boot-image.md](../docs/05-boot-image.md)。

`kernel` 和 `rootfs` 现在是真正的 Buildroot 构建，不再是占位文件：

- Buildroot `2025.02.20`
- `qemu_x86_64_defconfig`，Linux `6.12.27`
- `kernel` 产出 `bzImage`
- `rootfs` 产出 Buildroot 的 `rootfs.tar.gz`
- `initrd` 仍是极简占位 cpio，用来保持四段契约完整
- `images` 把三者装进 ext4 磁盘镜像，但还没有接分区表和 bootloader

## 布局

```text
demo/
├── Earthfile                 # 总入口：+all
├── buildroot/
│   └── Earthfile             # +source：按版本缓存 Buildroot 源码
├── kernel/
│   └── Earthfile             # +kernel：Buildroot 编出 bzImage
├── initrd/
│   ├── Earthfile             # +initrd：占位 cpio
│   └── init
├── rootfs/
│   └── Earthfile             # +rootfs：Buildroot 编出 rootfs.tar.gz
└── images/
    └── Earthfile             # +images / +verify
```

## Buildroot 版本与缓存

版本通过参数传入，默认值写在根 Earthfile 和三个模块的 Earthfile 里：

```text
BUILDROOT_VERSION=2025.02.20
BUILDROOT_SHA256=fa79fa606387b3d485a6cfd30eb2302b2cc30775ffb668f2a1269ff4c9674b6b
```

`buildroot+source` 是单独的一层：下载 tarball、校验 sha256、`SAVE ARTIFACT`。`RUN` 里引用了版本和校验和，所以只有换版本（或换校验和）时这一层才失效。

Buildroot 自己的下载缓存、构建输出和 ccache 也是独立缓存层：

| 缓存 | Earthly `CACHE` id | 内容 |
| --- | --- | --- |
| 下载 | `buildroot-dl-${BUILDROOT_VERSION}` | `BR2_DL_DIR`，Buildroot 拉取的 tarball |
| kernel 输出 | `buildroot-out-kernel-alpine320-${BUILDROOT_VERSION}` | `O=` 构建目录、工具链、内核对象 |
| rootfs 输出 | `buildroot-out-rootfs-alpine320-${BUILDROOT_VERSION}` | `O=` 构建目录、工具链、BusyBox、rootfs |

缓存 id 带版本号：同一版本重复构建走增量；换版本会拿到一组新缓存，不会混用旧工具链。下载缓存用 `--sharing shared`，允许 `+all` 并行构建 kernel/rootfs 时共用。没有启用 ccache：Buildroot 的 ccache 会引入 host-cmake，而 Alpine 的 GCC 13 在编译 host-cmake 时会 ICE。

## 产物契约

| 提供方 | 产物 | 格式 | 消费方 |
| --- | --- | --- | --- |
| `buildroot` | 源码 tarball（artifact 内部使用） | `.tar.xz` | `kernel`、`rootfs` |
| `kernel` | `bzImage` | x86_64 Linux 内核 | `images` |
| `kernel` | `kernel.manifest` | `key=value`，含 Buildroot 版本与 sha256 | `images` |
| `initrd` | `initrd.cpio.gz` | newc cpio + gzip（占位） | `images` |
| `initrd` | `initrd.manifest` | `key=value`，含 sha256 | `images` |
| `rootfs` | `rootfs.tar.gz` | Buildroot rootfs，tar + gzip | `images` |
| `rootfs` | `rootfs.manifest` | `key=value`，含 Buildroot 版本与 sha256 | `images` |
| `images` | `disk.img` | 128 MiB ext4，内含 `/boot/bzImage`、`/boot/initrd.cpio.gz` | 发布 |
| `images` | `bundle.tar.gz` | 四个模块产物 + manifest 的打包 | 发布 |
| `images` | `images.manifest` | `key=value`，含镜像与 bundle 的 sha256 | 发布 |

约束：

- 每个模块自带 `toolchain` target，不 `FROM` 其他模块的构建环境。
- `kernel`、`rootfs` 通过 `COPY ../buildroot+source/buildroot.tar.xz` 取源码。
- `images` 只通过 artifact 引用拿 `bzImage`、`initrd.cpio.gz`、`rootfs.tar.gz`。

## 运行

需要 EarthBuild `v0.8.20` 和可用的 Docker/Podman。所有模块的构建环境统一基于 `alpine:3.20`。

```bash
cd demo

# 构建全部模块并执行契约校验
earth +all

# 只构建单个模块
cd buildroot && earth +source
cd ../kernel && earth +kernel
cd ../initrd && earth +initrd
cd ../rootfs && earth +rootfs
cd ../images && earth +images && earth +verify
```

首次构建会下载 Buildroot、Linux 内核、BusyBox 和工具链源码，并编译两套工具链（kernel 与 rootfs 各自独立），耗时明显长于之前的占位版本；后续同一版本走缓存和增量。

换 Buildroot 版本时同时给出版本和校验和：

```bash
earth +all \
  --BUILDROOT_VERSION=2025.02.20 \
  --BUILDROOT_SHA256=fa79fa606387b3d485a6cfd30eb2302b2cc30775ffb668f2a1269ff4c9674b6b
```

只改 `BUILDROOT_VERSION` 不改 SHA 会校验失败，这是故意的：避免版本号和实际源码不一致。

### Docker Hub 无法访问

如果报错包含 `dial tcp [2a03:...]:443`、`auth.docker.io/token` 或 `registry-1.docker.io`，说明 BuildKit 直连 Docker Hub 失败，和 Docker 账号无关。

配置 `~/.earth/config.yml`（Windows 为 `C:\Users\<你>\.earth\config.yml`）：

```yaml
global:
  buildkit_additional_config: |
    [registry."docker.io"]
      mirrors = ["docker.1ms.run"]
```

PowerShell 生成：

```powershell
New-Item -ItemType Directory -Force "$HOME\.earth" | Out-Null
@'
global:
  buildkit_additional_config: |
    [registry."docker.io"]
      mirrors = ["docker.1ms.run"]
'@ | Set-Content -Encoding ascii "$HOME\.earth\config.yml"
Get-Content "$HOME\.earth\config.yml"
```

仍然直连 `registry-1.docker.io` 时，用显式配置验证：

```powershell
earth --config "$HOME\.earth\config.yml" +all
```

常见原因是配置写到了 WSL/Git Bash 的 HOME，或写成了 `config.yaml`。镜像站是第三方服务，生产环境应换成公司内网 registry 或可信镜像。

## Wrapper

`earthw` 是 demo 的薄封装，只做三件事：切到对应模块目录、调用 `earth +target`、注入基础镜像参数。

```bash
# Linux / macOS / WSL / Git Bash
./earthw all
./earthw kernel
./earthw verify
./earthw clean

# Windows PowerShell
./earthw.ps1 all
./earthw.ps1 verify
```

如果 `./earthw` 提示 Permission denied，先执行 `chmod +x earthw`，或直接用 `sh ./earthw`。

| 子命令 | 实际执行 |
| --- | --- |
| `all` | `earth +all` |
| `kernel` | `cd kernel && earth +kernel` |
| `initrd` | `cd initrd && earth +initrd` |
| `rootfs` | `cd rootfs && earth +rootfs` |
| `images` | `cd images && earth +images` |
| `verify` | `cd images && earth +verify` |
| `clean` | 删除各模块 `out/` 与 `.tmp-earth-out` |

环境变量：

| 变量 | 默认值 | 用途 |
| --- | --- | --- |
| `EARTH_BIN` | 自动查找 | earth 可执行文件；依次查找 PATH、`~/.local/bin`、`~/.earth/bin`、`~/bin`、`~/scoop/shims`、WinGet Links、Chocolatey |
| `ALPINE_IMAGE` | `alpine:3.20` | 基础镜像，可换成镜像站地址 |
| `BUILDROOT_VERSION` | 空（用 Earthfile 默认值） | 传给 `--BUILDROOT_VERSION` |
| `BUILDROOT_SHA256` | 空（用 Earthfile 默认值） | 换版本时一起传，避免校验失败 |
| `EARTH_FLAGS` | 空 | 传给 earth 的全局参数，例如 `--ci` |

示例：

```powershell
$env:ALPINE_IMAGE = 'docker.1ms.run/library/alpine:3.20'
$env:BUILDROOT_VERSION = '2025.02.20'
$env:BUILDROOT_SHA256 = 'fa79fa606387b3d485a6cfd30eb2302b2cc30775ffb668f2a1269ff4c9674b6b'
./earthw.ps1 all
```

## 契约校验

`images+verify` 会检查：

- `bzImage` 存在且大于 1 MB。
- `rootfs.tar.gz` 里包含 `bin/busybox`。
- 三份产物的 sha256 与各自 manifest 一致。
- `bundle.tar.gz` 中包含 `bzImage`、`initrd.cpio.gz`、`rootfs.tar.gz`。
- `disk.img` 与 `bundle.tar.gz` 非空。

手动检查：

```bash
cd demo/images
tar -tzf out/bundle.tar.gz
file out/disk.img
cat out/images.manifest
```

## 范围与限制

- `kernel`、`rootfs` 是真实 Buildroot 产物；`initrd` 仍是占位。
- 配置来自上游 `qemu_x86_64_defconfig` 加构建期 sed 修改，是验证基线；项目尚未落地 `BR2_EXTERNAL` 外部树与节点 defconfig。
- `disk.img` 只是 ext4 根文件系统 + `/boot` 内容，没有分区表和 bootloader，不是可直接启动的最终镜像。启动链按 [../docs/05-boot-image.md](../docs/05-boot-image.md) 接 `genimage`。
- 两套 Buildroot 构建各自独立，是为保持模块边界；换来的代价是首次构建时间更长。
