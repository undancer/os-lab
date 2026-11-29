# 07 其他路线与选型

## 目标

了解除 Buildroot 之外的主流自定义 Linux 路线，知道每种方案解决什么问题、代价是什么，并能给出有依据的选型结论。本章不追求把每条路线都做成完整手册，只给定位、最小可跑路径和判断依据。

## 对比总表

| 方案 | 定位 | 产物 | 学习成本 | 包生态 | 可复现性 |
| --- | --- | --- | --- | --- | --- |
| Buildroot | 通用构建系统，一次构建出完整镜像；本项目用它构建 x86_64 不可变节点 OS | rootfs + 内核 + 镜像 | 低 | 中（约 2000+ 包，可自建） | 高（固定版本 + 配置即代码） |
| Yocto / Poky | 面向产品化与多机型，BSP 与分层 | 镜像、SDK、包源 | 高 | 高（OpenEmbedded 层） | 高（但构建重、配置复杂） |
| LFS | 教学与完全掌控 | 从源码手工装出的系统 | 很高 | 无（全部自己编） | 中（步骤固定，但版本需自行锁定） |
| Debian live-build | 基于 Debian 的可启动系统 | live ISO | 低 | 极高（Debian 仓库） | 中（依赖仓库快照） |
| Alpine | 极小体积的通用发行版 | rootfs / ISO / 容器镜像 | 低 | 中（apk） | 高（版本固定） |
| Arch（archiso） | 滚动更新的桌面/救援系统 | ISO | 中 | 高（AUR 另算） | 低（滚动源） |
| NixOS | 声明式、可回滚的系统 | ISO / 镜像 / 配置 | 高 | 高（nixpkgs） | 很高 |
| OpenWrt | 路由器与网络设备固件 | sysupgrade 镜像 | 中 | 中（网络方向强） | 高 |
| 容器/节点 OS（k3os、Talos、Kairos、Flatcar 等） | 专为运行容器与 Kubernetes 的不可变节点系统 | 可启动镜像（ISO/磁盘/云镜像） | 中 | 低（节点不装包，应用走容器） | 高（镜像即版本，A/B 回滚） |

## 1. Yocto / Poky

**适合**：需要 BSP 分层、多个硬件型号、SDK 交付、长期维护和 CVE 跟踪的产品化项目（嵌入式、专用设备或自研硬件）。

**不适合**：只想快速做一个能启动的小系统；Yocto 的元数据与构建系统本身就是一个学习项目。

最小路径（官方 Poky）：

```bash
git clone https://git.yoctoproject.org/poky
cd poky
git checkout -b mywork <稳定的发布分支标签>
source oe-init-build-env build
bitbake core-image-minimal
```

产物在 `tmp/deploy/images/<machine>/`。

与 Buildroot 的核心差异：

- Yocto 是「元数据 + 任务调度」，包由 recipe 描述，天然支持多机型和增量包管理。
- Buildroot 是「单一配置 + 一次性构建」，简单直接，但多机型与增量升级支持弱。
- Yocto 构建时间和磁盘占用显著更高；是否需要付这个成本，取决于产品生命周期。

## 2. Linux From Scratch（LFS）

**适合**：学习 Linux 系统由哪些部分组成、想完全掌控每一个文件。

**不适合**：需要交付和长期维护的产品；手工步骤多，升级成本高。

LFS 不提供「一条命令构建」。按官方书（当前稳定版）顺序执行：准备分区与工具链 → 交叉工具链 → 临时系统 → chroot 构建最终系统 → 配置启动。全过程以书中的命令与版本为准，不建议脱离书本自创顺序。

## 3. Debian live-build

**适合**：基于 Debian 包生态做桌面/救援/演示用可启动系统。

```bash
sudo apt install live-build
mkdir -p ~/live && cd ~/live
lb config
sudo lb build
```

产物为 `live-image-amd64.hybrid.iso` 之类的 ISO，可写 U 盘启动。定制点在 `config/` 目录（包列表、hooks、includes）。

代价：系统体积由 Debian 决定，裁剪粒度不如 Buildroot；可复现性依赖仓库快照（可用 snapshot.debian.org 固定）。

## 4. Alpine

**适合**：极小体积、容器友好、需要 apk 包管理的场景。

最小 rootfs（在 Alpine 环境或使用 apk-tools-static）：

```bash
mkdir -p rootfs
apk --root rootfs --initdb --arch x86_64 \
  -X https://dl-cdn.alpinelinux.org/alpine/v3.21/main \
  add alpine-base
```

或使用官方脚本 `alpine-make-vm-image` 生成可启动镜像。Alpine 的 musl + BusyBox 组合体积小，但与 glibc 二进制不兼容，闭源软件支持有限。

## 5. Arch Linux（archiso）

**适合**：滚动更新的桌面系统、救援盘、需要最新软件包的场景。

```bash
sudo pacman -S archiso
sudo mkarchiso -v -w /tmp/archiso-work -o /tmp/archiso-out \
  /usr/share/archiso/configs/releng
```

定制通过复制 `releng` 配置目录后修改 `packages.x86_64`、`airootfs/`、`profiledef.sh` 完成。

代价：滚动更新意味着「今天能构建」不等于「三个月后还能构建」，可复现性需要自己锁包版本。

## 6. NixOS

**适合**：声明式管理、可回滚、开发与生产一致的系统。

```bash
# 在已安装 Nix 的环境
nixos-generate -f iso -c /etc/nixos/configuration.nix
```

或在 flake 中定义 `nixosConfigurations` 后用 `nix build` 产出镜像。系统由一份配置完全描述，回滚是切换 generation，而不是重装。

代价：Nix 语言与生态需要专门学习；非 Nix 打包的软件接入成本高。

## 7. OpenWrt

**适合**：路由器、网关、网络设备固件。

```bash
git clone https://git.openwrt.org/openwrt/openwrt.git
cd openwrt
./scripts/feeds update -a && ./scripts/feeds install -a
make menuconfig
make -j"$(nproc)"
```

产物在 `bin/targets/<target>/<subtarget>/`。它的包管理与配置模型（UCI）与通用发行版差异较大，不适合当通用服务器系统用。

## 8. Kubernetes 专用与不可变容器 OS（k3os 一族）

这一族不是「通用发行版上装个 kubelet」，而是把节点操作系统当成可整体替换的镜像来交付：根文件系统只读、系统更新走 A/B 分区或整镜像替换、配置在启动时由声明式文件注入、节点上不装包管理器，应用只以容器形式运行。

本节结论核对时间：2026-11-28。项目状态与版本变化快，引用前先看官方仓库与发布页。

### 8.1 共同设计模式

| 特征 | 典型做法 | 解决的问题 |
| --- | --- | --- |
| 镜像化交付 | 内核、用户态、容器运行时打进同一个可启动镜像 | 节点之间完全一致，可整机替换 |
| 只读根 | `/usr` 或整个根只读，运行期数据放独立可写分区 | 防止漂移，重启即回到已知状态 |
| 原子更新与回滚 | A/B 分区或 OSTree/快照切换，失败可回到上一版本 | 升级失败不会把节点变成砖 |
| 声明式配置 | cloud-init、Ignition 或专有 API，启动时应用 | 不靠登录机器手工改配置 |
| 无包管理、常无 SSH | 节点上不装包，排障走 API 或容器 | 缩小攻击面，降低维护面 |

### 8.2 k3os 案例

k3os 由 Rancher Labs 发起，设计目标只有三条：只为运行 k3s 而存在的极小系统；集群引导完成后用 `kubectl` 管理 OS；镜像可灵活产出，便于批量装机。k3os 与 k3s 的升级都由 k3OS operator 完成。

文件系统布局是理解它的关键（来自官方 README）：

```text
/etc        临时，重启还原；要持久化必须写进 config.yaml
/usr        只读；/usr/local 指向 /var/local，可写
/k3os       系统文件：squashfs 镜像与 k3os、k3s、内核二进制，启动时选版本组装
/home /var /opt /usr/local    持久化
```

上游来源：用户态二进制大多取自 Alpine 并重新打包；内核源码取自 Ubuntu 20.04 LTS；部分代码与设计灵感来自 LinuxKit。

安装与配置要点：

- live ISO 至少 2GB 内存，装到本地磁盘至少 1GB。
- 从 ISO 启动后执行 `sudo k3os install`；默认要求一块 ext4、至少 2GB、卷标为 `K3OS_STATE` 的分区。
- 自动化安装走内核命令行（`k3os.mode=install`、`k3os.install.*`），可配合 PXE、Packer；也支持 `--takeover` 覆盖已有 Linux 系统、ARM 板解包 rootfs、用 `grub-mkrescue` 重制 ISO。
- 配置是 cloud-init 风格的单个 `config.yaml`：`/k3os/system/config.yaml` 属安装期内容，运行中不应修改；`/var/lib/rancher/k3os/config.yaml` 与 `config.d/*` 在运行期生效，可由 Kubernetes 侧的 operator 管理。

项目状态与教训：

- 官方 README 已明确：k3os 不再维护，由 Elemental 接替，仓库不再接收 PR 与 issue。最后一个稳定版是 `v0.21.5-k3s2r1`，2021-10-09 发布。
- 节点 OS 是长生命周期基础设施。k3os 证明了「启动快、体积小、用 Kubernetes 管 OS」可行，但选型还必须看维护承诺与迁移路径；只看当下能跑通会留下迁移债。
- 它的设计被同类项目继承：只读 `/usr`、`/etc` 临时化、系统文件集中放 squashfs、cloud-init 风格配置，在今天的不可变节点 OS 上仍能看到。

### 8.3 三个仓库与一条启动链

一个能启动的 Linux 分三层：内核、initramfs/initrd、rootfs；最后再把它们打包成 ISO 或 rootfs tar。k3os 的三个仓库不是三个并列项目，而是这条链上的三段：`k3os-kernel` 出内核，`k3os-initrdfs` 出早期 initrd，`k3os` 主仓库出 rootfs 并完成打包。三者现在都已归档。

| 启动层 | 仓库 | 负责产出 | 在主仓库流水线中的位置 |
| --- | --- | --- | --- |
| 内核 | `k3os-kernel`（归档于 2024-02） | `vmlinuz`、modules、firmware、headers，打成三个 tar.xz | `10-kernel-stage1` 下载；`40-kernel` 转成 `kernel.squashfs` |
| initramfs/initrd | `k3os-initrdfs`（2019-04 后停更） | 最小 initrd 用户态，用 Buildroot 构建 | 早期方案；后来改为 `40-kernel` 用内核模块加 k3os 程序现场 `cpio \| gzip` 生成 |
| rootfs | `k3os` 主仓库（归档于 2023-12） | 只含 `/usr` 的 `rootfs.squashfs`、自解压 k3os、`/init` 脚本 | `20-progs`、`20-rootfs`、`30-bin` |
| 打包 | `k3os` 主仓库 | `/k3os/system` 版本目录、ISO、rootfs tar、升级镜像 | `50/60-package`、`70-iso`、`80-tar`、`output` |

启动时的衔接顺序：

1. bootloader 加载 `vmlinuz` 与 `initrd`。
2. initrd 里的 `/init` 就是 k3os 程序：找到状态分区，按版本把 `/k3os/system` 下的 k3os、k3s、内核组装起来。
3. 切到 rootfs 后执行 overlay 带来的 `/init` 脚本，依次做 `bootstrap`、`mode`、`boot`。
4. 最后 `exec /sbin/init`（仍是 k3os 这个多合一程序），拉起系统服务与 k3s。

这也解释了三者的耦合关系：内核与 initrd 必须同一版本配套，rootfs 的 `/usr` 只读、靠 `/k3os/system` 挂载系统文件；所以换内核要动 `k3os-kernel` 并重新生成 initrd，不能只替换 rootfs。

主仓库负责后两层（rootfs 与打包），内部按职责分目录：

| 目录 | 内容 |
| --- | --- |
| `images/` | 编号 Dockerfile 流水线，编号即构建顺序，目录名后缀决定镜像名 |
| `overlay/` | 覆盖进 rootfs 的 `/etc`、`/init`、`/libexec`、`/sbin`、`/share` |
| `pkg/` | Go 包：`cc`（cloud-init 配置）、`cli`、`cliinstall`、`config`、`mode`、`module`、`system` 等 |
| `package/` | 升级用容器镜像（scratch + `/k3os/system`）与 Packer 模板 |
| `scripts/` | 每个脚本名就是一个 make 目标：`build`、`package`、`ci`、`test`、`validate`、`run-qemu` 等 |
| `install.sh` | 可独立运行的安装脚本，同时会被复制进 rootfs |

构建入口是 Makefile 加 dapper（Rancher 的容器化构建包装器）：

- `make`：下载 dapper 后执行 `scripts/default`，即 build + package。
- `make ci`：build → test → validate → package；`make release` 等同 ci。
- `make build` 只构建 `images/` 下的编号镜像；`make package` 才产出 `dist/artifacts` 和升级镜像。
- 版本由 `scripts/version` 从 git tag/commit 生成，工作区有改动时 TAG 退化为 `dev`；镜像名统一为 `rancher/k3os-<image>:<tag>`。

三层在主仓库里被组织成一条编号镜像流水线，后一阶段通过 `FROM ${REPO}/k3os-<上一阶段>:${TAG}` 取前一阶段产物：

| 阶段 | 产出镜像 | 关键动作 |
| --- | --- | --- |
| `00/03/05-base` | `k3os-base` | Alpine 3.14 加系统包；03 补 `virt-what`，05 补 `grub-bios`、`open-vm-tools`，三个阶段叠成同一镜像 |
| `10-gobuild` | `k3os-gobuild` | golang 1.16 加 gcc/musl 工具链 |
| `10-k3s` | `k3os-k3s` | 下载固定版本 k3s 与安装脚本（master 上写死 `v1.23.3+k3s1`），准备 `k3s/kubectl/crictl/ctr` |
| `10-kernel-stage1` | `k3os-kernel-stage1` | 在 Ubuntu focal 中下载 k3os-kernel 发布的内核包，跑 `mkinitramfs`，导出 initrd 所需模块与固件清单 |
| `20-progs` | `k3os-progs` | 编译 linuxkit `metadata`（v0.8）与 k3os 主程序，拉取 kubectx（v0.7.0） |
| `20-rootfs` | `k3os-rootfs` | 把 base 的用户态整理成只有 `/usr` 的树，删掉 apk，`/usr/local -> /var/local`，叠加 `overlay/`，`mksquashfs` 出 `rootfs.squashfs` |
| `30-bin` | `k3os-bin` | 生成自解压二进制：k3os 程序 + `_sqmagic_` 分隔符 + `rootfs.squashfs` |
| `40-kernel` | `k3os-kernel` | `depmod` 后 `mksquashfs` 出内核 squashfs；把 k3os 放进 initrd，`cpio \| gzip` 生成 initrd；保留 `vmlinuz` 与版本号 |
| `50-package` | `k3os-package` | 组装 `/k3os/system/k3s/<ver>` 与 `/k3os/system/k3os/<ver>`，建 `current` 软链与 `/sbin` 入口，`init -> k3os` |
| `60-package` | `k3os-package` | 补上 `/k3os/system/kernel/<ver>/{initrd,kernel.squashfs}` 与 `current` |
| `70-iso` | `k3os-iso` | `grub-mkrescue` 生成 `k3os.iso`（volid `K3OS`），带占位 `config.yaml` |
| `80-tar` | `k3os-tar` | 生成 `userspace.tar` |
| `output/01-full`、`01-lite` | 最终产物 | 汇总为 `k3os-<arch>.iso`、`vmlinuz`、`initrd`、`kernel.squashfs`、rootfs tar.gz；full 全量，lite 只给 rootfs |

`make package` 还会把 `/k3os/system` 打成升级用容器镜像（scratch 基础、`ENTRYPOINT k3os`），保存为 `dist/images.tar`；README 说明升级由当时仍在开发中的 k3OS operator 通过 Kubernetes 下发。

内核层不在主仓库编译，而是在 `k3os-kernel` 里单独构建：

1. dapper 镜像用 Ubuntu bionic 的源码 deb 作输入，构建环境是 gcc 9.2，预下载固定版本的 `linux-source-5.0.0` 与 `linux-firmware`。
2. `scripts/prepare`：解包源码、套 `patches/`、按 WireGuard 官方方法生成兼容补丁并打开 `CONFIG_WIREGUARD=m`。
3. `scripts/build`：走 Ubuntu 的 `debian/rules binary-headers binary-generic`，关闭 zfs 与 nvidia 模块。
4. `scripts/package`：拆 deb 后打三个 tar.xz：`kernel-headers-generic`、`kernel-generic`（vmlinuz、modules、firmware）、`kernel-extra-generic`。

主仓库只下载这些 tar.xz 再组装。要换内核版本或加驱动，改 `k3os-kernel` 并重新发版，而不是动主仓库。initrd 层同理：早年由 `k3os-initrdfs` 单独提供，后来并进主仓库的 `40-kernel` 现场生成，仓库分层的历史只留在命名里。

照这套流程复现时要注意五点：

- 全程依赖 Docker、dapper 和 `--privileged`；内核构建还依赖 apt 能取到当年固定版本的 deb 包。
- 版本全部写死：Alpine 3.14、golang 1.16、k3s `v1.23.3+k3s1`、内核 5.4.0-88。这是 2021 年的锁版，今天直接照跑会先遇到软件源下架。
- 归档时的 master 自身就有版本错位：`k3os-kernel` 的 dapper 用 5.0 源码、打包脚本按 `5.0.*` 命名，主仓库 stage1 却下载 5.4.0-88 的发布包。想复现得先把两边的版本对齐，不能假定 clone 下来就能跑通。
- 没有校验和锁定与时间戳归一化，apk/apt 在线取包，属于「能构建」而非第 08 章所说的「可复现构建」。
- 构建里没有预置 air-gap 镜像：`10-k3s` 只取 k3s 二进制与安装脚本。离线部署需要自己把镜像包加进 rootfs，对应 8.5 的预置镜像那一层。

#### 我们的布局决定：同仓分层

对照 k3os 的多仓拆分，我们采用同样的三层模块化，但把三个模块放进一个仓库：

| 模块 | 职责 | 产物 |
| --- | --- | --- |
| kernel | 内核版本、配置片段、补丁 | 内核与模块包 |
| initrd | initramfs 用户态与生成逻辑 | initrd |
| rootfs | 只读根文件系统；k3s 侧内容（二进制、镜像预置、启动参数）放在模块内 | rootfs 镜像 |

- 模块边界不合并：各自有独立构建入口与产物，只通过产物契约交互，不互相引用源码。
- 仓库只有一个：一次提交、一个 tag 同时锁定三层版本。k3os 归档时内核 5.0/5.4 的错位、跨仓才能对齐的问题，在单仓里可以在同一个评审与回归里解决。
- 组合与打包独立于三个模块：仓库根另设 `images/`，负责把三层组装成 ISO、磁盘镜像与 rootfs tar。
- 目录按模块各设一级目录（`kernel/`、`initrd/`、`rootfs/`），不放平到仓库根，避免模块边界随文件增长而消失。

### 8.4 主要替代方案

| 方案 | 维护与状态 | 底座与构建方式 | 配置/管理接口 | 更新模型 | 适合 |
| --- | --- | --- | --- | --- | --- |
| Elemental | Rancher/SUSE，活跃；k3os 官方指定的后继 | 基于 SLE Micro，用 OCI 镜像构建节点 OS（elemental-toolkit / elemental-cli） | Rancher Manager + CRD，或 CLI | A/B 镜像切换 | 已用 Rancher 管理集群；x86-64 边缘节点（ARM 仍为开发阶段） |
| Talos Linux | Sidero Labs，活跃 | 自建极小系统，无 SSH/shell | 单一 gRPC API（`talosctl`），声明式机器配置 | 整镜像升级，控制面由系统自身承载 | 希望节点像设备一样被 API 驱动运维 |
| Kairos | CNCF Sandbox（2024-04-13 接受），活跃 | 元发行版：可基于 Alpine、Debian、Fedora、Ubuntu、openSUSE、Rocky 等构建（BYOI），节点 OS 即 OCI 镜像 | cloud-init 风格配置；k3s / k0s provider | A/B 原子升级与回滚 | 边缘、多站点，想沿用现有发行版底座 |
| Flatcar Container Linux | CNCF Incubating（2024-08-02 接受），活跃 | 继承 CoreOS Container Linux 的镜像化容器主机 | Ignition/Butane 声明式配置，自动更新服务 | 分区 A/B 自动更新，可锁定版本 | 通用容器主机，不绑定某个 K8s 发行版 |
| Fedora CoreOS | Fedora 项目，活跃 | rpm-ostree / OSTree | Ignition 配置；Zincati 自动更新 | OSTree 部署，原子升级与回滚 | 想要 RPM/Fedora 生态的容器主机 |
| Bottlerocket | AWS，活跃 | Rust/Go 编写，约 50 个包，根文件系统用 dm-verity 校验 | TOML 设置 + 管理 API | 镜像级更新，TUF 校验；分 EKS/ECS 变体 | AWS 上的 EKS/ECS 节点 |
| openSUSE MicroOS / SLE Micro | SUSE，活跃 | 只读 btrfs 根 + 事务更新，滚动发布 | `transactional-update`，首次启动用 Ignition/combustion | 快照回滚 | SUSE 生态的容器主机；SLE Micro 是 Elemental 的底座 |

选这一族时优先看三件事：目标硬件是否有官方镜像或构建路径；配置与升级是否完全无需登录机器；维护方是否给出明确的支持周期。

### 8.5 与 Buildroot 路线的边界

- 适合用现成不可变 OS：目标是标准 x86-64 或常见 ARM 板上的 Kubernetes 节点，接受「节点不装包、只跑容器」，需要无人值守更新与回滚。
- 适合继续用 Buildroot：硬件是自定义或需要特定驱动/BSP，系统的主要职责不是跑 Kubernetes，或需要精确控制内核、启动时间、分区布局与整镜像交付。
- 中间路线：用 Buildroot 做只读根 + 双分区 + 自带升级代理，等价于自己造一个迷你版容器 OS。成本主要不在构建，而在更新、回滚与配置注入的可靠性。
- **本项目的选择就是这条中间路线**：目标平台是 x86_64 服务器节点，按 k3os 的模式用 Buildroot 构建只读根与整镜像。当前仓库已实现 `kernel` / `rootfs` / `images` 的分层构建与产物契约；bootloader 接入、A/B 分区与升级代理尚未实现，现状见 [demo/README.md](../demo/README.md) 与 [05-boot-image.md](05-boot-image.md)。
- 预置镜像这一层：k3s 支持 air-gap，把 `k3s-airgap-images-<arch>.tar`（新版本为 `.tar.zst`）放到 `/var/lib/rancher/k3s/agent/images/` 即可离线启动；这类节点 OS 通常把初始化所需镜像预置进系统镜像。本手册暂不展开，只登记这一层存在——自建时要决定镜像由谁构建、如何随版本更新、如何校验。

### 8.6 参考资料

- k3os 仓库与状态说明：<https://github.com/rancher/k3os>
- k3os 发布记录：<https://github.com/rancher/k3os/releases>
- k3os 内核仓库：<https://github.com/rancher/k3os-kernel>
- k3os 早期 initrd 仓库：<https://github.com/rancher/k3os-initrdfs>
- Elemental 文档：<https://elemental.docs.rancher.com/>
- Talos Linux：<https://www.talos.dev/>
- Kairos：<https://kairos.io/>；CNCF 项目页：<https://www.cncf.io/projects/kairos/>
- Flatcar：<https://www.flatcar.org/>；CNCF 接纳公告：<https://www.cncf.io/blog/2024/10/29/flatcar-brings-container-linux-to-the-cncf-incubator/>
- Fedora CoreOS 文档：<https://docs.fedoraproject.org/en-US/fedora-coreos/>
- Bottlerocket：<https://bottlerocket.dev/>
- openSUSE MicroOS：<https://microos.opensuse.org/>
- k3s air-gap 安装：<https://docs.k3s.io/installation/airgap>

## 选型结论

| 你的目标 | 推荐 |
| --- | --- |
| 要把整机做成完整、可控、只读/不可变的系统镜像（含节点 OS） | **Buildroot** |
| 多硬件型号、长期维护、要 BSP 与 SDK | Yocto |
| 想彻底理解 Linux 组成 | LFS |
| 基于 Debian 生态做可启动系统 | live-build |
| 极小容器/边缘 rootfs | Alpine |
| 最新软件的桌面/救援盘 | Arch |
| 声明式、可回滚的系统 | NixOS |
| 路由器/网关 | OpenWrt |
| Kubernetes 节点的不可变 OS | Talos（API 驱动）、Kairos（BYOI/边缘）、Flatcar（通用容器主机）、Elemental（Rancher 生态） |
| 自定义硬件、要完全掌控启动链 | **Buildroot**（更新与回滚自建） |
| 延续 k3os 思路的 x86_64 不可变节点 OS | **Buildroot** + 自建 A/B 与升级代理（本项目路线，见 8.5） |

判断顺序建议：

1. 目标是不是「只跑容器的 Kubernetes 节点」→ 是则先用第 8 节的现成不可变 OS，不必自建。
2. 是否需要「一次性产出完整镜像」→ 是则 Buildroot 或 Yocto。
3. 是否需要多机型、包级增量升级、SDK 交付 → 是则 Yocto。
4. 是否可以接受 Debian/Arch 的体积与生态锁定 → 是则直接用现成发行版定制，不必自建。
5. 是否需要声明式与回滚 → NixOS。

## 验证清单

- [ ] 能用一句话说清每个方案的定位与代价
- [ ] 至少实际跑通一个非 Buildroot 路线的最小示例
- [ ] 选型结论能对应到具体需求（体积、维护周期、硬件数量、团队技能）
- [ ] 能说清 k3os 的停止维护时间、原因与后继项目
- [ ] 能区分不可变节点 OS 与「通用发行版 + kubelet」在更新、回滚、配置注入上的差异
- [ ] 选型时能回答「Kubernetes 初始化镜像由谁预置、如何随版本更新」

## 版本升级影响

本章各命令的版本敏感点：

- Yocto 的分支标签与 `poky` 结构随版本变化，以 release 说明为准。
- Alpine 的版本号（如 `v3.21`）需替换为当前稳定分支。
- archiso 的 profile 路径与 `profiledef.sh` 字段随版本调整。
- OpenWrt 的 feeds 与 target 名称随版本变化。
- k3os 已停止维护（最后稳定版 `v0.21.5-k3s2r1`，2021-10-09），不存在升级路径，只能迁移。
- Elemental、Kairos、Talos 迭代较快，组件名与命令以官方文档当前版本为准；本章不锁版本。
- k3s 的 air-gap 镜像包在 `v1.40` 起改用 `.tar.zst` 并迁移到 `ghcr.io`；沿用旧脚本时需要同步。
- Flatcar、Bottlerocket 的更新通道、变体与云厂商支持范围随版本变化，以官方发布说明为准。
