# 自定义 Linux 构建手册

这是一套以 **Buildroot** 为主线、可照着操作的自定义 Linux 系统构建文档。目标是从零做出一个能启动、能登录、能按需裁剪的 Linux 系统，并把过程固定成可重复的工程。

项目定位是延续 k3os 思路的 **x86_64 不可变节点 OS**：根文件系统只读、系统按整镜像交付、更新走 A/B 分区。Buildroot 只负责构建，QEMU 只负责验证；跨架构章节是移植参考，不是交付目标。

## 基线

| 项目 | 取值 | 说明 |
| --- | --- | --- |
| Buildroot | `2025.02.20`（2025.02.x LTS） | 长期支持系列，官方维护到 2028-03；示例中的 `BR2_*` 选项以此版本为准 |
| 宿主系统 | Ubuntu 24.04 LTS x86_64 | 其他发行版的依赖差异见 [00-environment.md](00-environment.md) |
| 目标平台 | x86_64 服务器节点 | 主线交付；当前仓库实现到 kernel/rootfs/images 分层构建 |
| 验证基线 | QEMU x86_64（`qemu_x86_64_defconfig`） | 只用于验证工具链与产物契约，不是节点最终配置 |
| 跨架构 | QEMU aarch64 / RISC-V、板级移植 | 仅作移植参考，见 [06-cross-arch.md](06-cross-arch.md) |
| Shell | bash | 所有命令均在 Linux 环境中执行 |

## 文档状态

- 命令、路径与配置项依据 Buildroot 2025.02 官方手册与源码整理。
- 编写环境是 Windows，文档中的编译与启动命令**未在本机实跑**；每章末尾给出验证步骤，首次执行请以你的实际输出为准，并把差异回报到对应章节。
- 文中不写「最新版」，所有版本号都是固定值；升级版本时需要同步修改的内容集中在各章「版本升级影响」小节。

## 目录

| 章节 | 内容 |
| --- | --- |
| [00-environment.md](00-environment.md) | 宿主机准备：系统要求、依赖、大小写敏感文件系统、QEMU、ccache |
| [01-buildroot-basics.md](01-buildroot-basics.md) | Buildroot 最小系统：获取、编译、QEMU 启动与登录 |
| [02-buildroot-config.md](02-buildroot-config.md) | 配置体系：menuconfig、defconfig、输出目录、`BR2_EXTERNAL` 外部树 |
| [03-kernel.md](03-kernel.md) | 内核定制：版本、配置片段、模块加载、内核命令行（设备树为跨架构移植参考） |
| [04-rootfs.md](04-rootfs.md) | 根文件系统：init 选择、用户与密码、overlay、自建 package、只读根 |
| [05-boot-image.md](05-boot-image.md) | 启动链与镜像：x86_64 UEFI/GPT 节点镜像、genimage、A/B 分区；U-Boot 与 SD 卡仅作跨架构参考 |
| [06-cross-arch.md](06-cross-arch.md) | 跨架构验证与移植参考：aarch64 `virt`、RISC-V、树莓派（非目标平台） |
| [07-alternatives.md](07-alternatives.md) | 其他路线：Yocto、LFS、live-build、Alpine、Arch、NixOS、OpenWrt，以及 k3os/Talos/Kairos 等不可变节点 OS 与选型 |
| [08-reproducible-ci.md](08-reproducible-ci.md) | 可复现构建与 CI：下载缓存、容器化、产物校验、EarthBuild 构建、GitHub Actions 发布 |
| [09-troubleshooting.md](09-troubleshooting.md) | 故障排查：按现象索引 |
| [appendix/glossary.md](appendix/glossary.md) | 术语表 |

## 阅读路线

**路线 A：先跑起来（约 1 天）**
`00 → 01`，得到 QEMU 中可登录的最小系统。

**路线 B：做成自己的系统**
`01 → 02 → 03 → 04 → 05`，从配置体系到内核、根文件系统、节点可启动磁盘镜像。

**路线 C：先选型再动手**
`07 → 01`，先判断 Buildroot 是否适合你的场景，再进入实操。

## 统一约定

```text
$WORK=~/os-lab                     # 工作目录
$BR2=$WORK/buildroot-2025.02.20    # Buildroot 源码目录
$BR2_EXTERNAL=$WORK/br2-external   # 自定义外部树（第 02 章创建）
```

- 目录名与路径大小写敏感。Windows 上必须使用 WSL2 的 ext4 路径或 Linux 虚拟机，原因见 [00-environment.md](00-environment.md)。
- `output/` 是构建产物目录，可随时删除重建；真正需要纳入版本控制的是 `defconfig`、`BR2_EXTERNAL` 外部树和配置片段。
- 每章结构固定：目标 → 前置条件 → 操作步骤 → 验证 → 常见问题 → 版本升级影响。

## Buildroot 的数据流

```text
        .config / defconfig ─┐
     BR2_EXTERNAL 外部树 ────┼──> Buildroot ──> output/
        package 源码下载 ────┘                 ├── build/    各包源码与编译目录
                                               ├── host/     交叉工具链与宿主工具
                                               ├── staging/  目标 sysroot
                                               ├── target/   根文件系统暂存树
                                               └── images/   内核、rootfs、磁盘镜像
```

理解这五个输出目录是后续所有定制的基础：改配置影响 `.config`，改软件包影响 `build/`，改根文件系统内容影响 `target/`，最终产物在 `images/`。
