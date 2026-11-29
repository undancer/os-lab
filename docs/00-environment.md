# 00 环境准备

## 目标

准备一台可以完整编译 Buildroot 的 Linux 宿主机，并确认所有前置条件成立。本章结束时，`make`、交叉编译所需宿主工具、QEMU 都应可用。

## 前置条件

- 一台 x86_64 机器，能安装 Linux 或使用 WSL2。
- 至少 50 GB 可用磁盘（完整构建含下载缓存、构建目录与产物）。
- 建议 8 GB 以上内存；`make -j` 的并行度按 CPU 核数决定。
- 能访问外网下载软件包源码。

## 1. 宿主系统要求

| 项目 | 要求 | 检查命令 |
| --- | --- | --- |
| 架构 | x86_64 | `uname -m` |
| 文件系统 | **大小写敏感** | `df -T .` |
| Shell | bash | `echo $SHELL` |
| make | 3.81 及以上 | `make --version` |
| 磁盘 | ≥ 50 GB 可用 | `df -h .` |
| 内存 | ≥ 8 GB | `free -h` |

### 为什么必须大小写敏感

Buildroot 的构建目录中存在仅大小写不同的路径（例如内核源码里的同名文件），在 NTFS/APFS 默认的大小写不敏感文件系统上会出现文件互相覆盖、编译失败或产物异常。这是 Windows 与 macOS 用户最常见的第一个坑。

### Windows：使用 WSL2

1. 安装 WSL2 与 Ubuntu 24.04：

   ```bash
   wsl --install -d Ubuntu-24.04
   ```

2. 进入 WSL 后，**把工作目录放在 WSL 自己的 ext4 文件系统里**（如 `~/os-lab`），不要放在 `/mnt/c`、`/mnt/d` 下。`/mnt/*` 是 9P 挂载，既慢又不保证大小写语义。

   ```bash
   df -T ~            # 应显示 ext4
   mkdir -p ~/os-lab && cd ~/os-lab
   ```

3. 后续所有命令都在 WSL 的 bash 中执行。

### macOS / 其他场景

- macOS 的 APFS 默认大小写不敏感，需要单独创建一个大小写敏感的 APFS 卷来放构建目录。
- 最稳妥的方式是 Linux 虚拟机或 Docker（见 [08-reproducible-ci.md](08-reproducible-ci.md)）。

## 2. 安装依赖

### Debian / Ubuntu

```bash
sudo apt update
sudo apt install -y \
  build-essential git bc rsync wget cpio unzip file \
  bison flex libncurses-dev python3 perl tar gzip bzip2 patch \
  qemu-system-x86 qemu-system-arm qemu-system-misc
```

说明：

- `libncurses-dev` 供 `make menuconfig` 使用。
- `qemu-system-x86` 用于 x86_64 目标，`qemu-system-arm` / `qemu-system-misc` 分别覆盖 aarch64 与 RISC-V。
- 完整的强制/可选依赖清单以 Buildroot 官方手册「System requirements」为准；上面是 Ubuntu 上的最小可用集合。

### Fedora

```bash
sudo dnf groupinstall -y "Development Tools"
sudo dnf install -y git bc rsync wget cpio unzip file bison flex ncurses-devel \
  python3 perl tar gzip bzip2 patch qemu-system-x86 qemu-system-aarch64
```

### Arch Linux

```bash
sudo pacman -S --needed base-devel git bc rsync wget cpio unzip file bison flex \
  ncurses python perl tar gzip bzip2 patch qemu-system-x86 qemu-system-aarch64
```

## 3. 验证宿主环境

```bash
for c in gcc g++ make git bc bison flex python3 wget cpio unzip rsync file; do
  command -v "$c" >/dev/null || echo "MISSING: $c"
done
gcc --version | head -n1
make --version | head -n1
```

预期：没有任何 `MISSING` 输出，且 `make` 版本不低于 3.81。

检查 QEMU：

```bash
qemu-system-x86_64 --version
qemu-system-aarch64 --version
qemu-system-riscv64 --version   # 若安装了 qemu-system-misc
```

## 4. 可选：启用 ccache

多次重建时 ccache 能显著减少重复编译。Buildroot 内建支持：

```text
Build options -> Enable compiler cache (BR2_CCACHE)
```

打开后 Buildroot 会自己构建 `host-ccache`（不需要宿主另装 ccache），缓存默认在 `$HOME/.buildroot-ccache`，可用 `BR2_CCACHE_DIR` 改位置。第 02 章会说明如何写进 defconfig。

## 5. 目录约定

```bash
export WORK=~/os-lab
mkdir -p "$WORK"
cd "$WORK"
```

后续章节统一使用：

| 变量 | 含义 |
| --- | --- |
| `$WORK` | 工作目录，存放源码、外部树、构建输出 |
| `$BR2` | Buildroot 源码目录 |
| `$BR2_EXTERNAL` | 自定义外部树目录 |

建议把这三个变量写入 `~/.bashrc`，避免每次重新导出。

## 验证清单

- [ ] `uname -m` 输出 `x86_64`
- [ ] 工作目录所在文件系统为大小写敏感（`df -T` 显示 ext4/xfs 等）
- [ ] 依赖检查循环无 `MISSING`
- [ ] `make --version` ≥ 3.81
- [ ] `qemu-system-x86_64 --version` 可执行
- [ ] 磁盘可用空间 ≥ 50 GB

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 编译时报大小写冲突或文件被覆盖 | 工作目录在不敏感文件系统（NTFS/APFS/`/mnt/*`） | 移到 WSL 的 ext4 或 Linux 分区 |
| `make menuconfig` 报 ncurses 错误 | 缺 `libncurses-dev` / `ncurses-devel` | 按发行版安装开发包 |
| `bison: command not found` | 依赖未装全 | 重跑本章依赖安装命令 |
| `Permission denied` 访问 `/dev/kvm` | 当前用户不在 `kvm` 组 | `sudo usermod -aG kvm $USER` 后重新登录 |

## 版本升级影响

升级 Buildroot 版本时，本机依赖通常无需变化；若新版本引入新的宿主工具要求，以该版本手册的 System requirements 为准，并同步更新本章命令。
