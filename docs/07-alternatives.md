# 07 其他路线与选型

## 目标

了解除 Buildroot 之外的主流自定义 Linux 路线，知道每种方案解决什么问题、代价是什么，并能给出有依据的选型结论。本章不追求把每条路线都做成完整手册，只给定位、最小可跑路径和判断依据。

## 对比总表

| 方案 | 定位 | 产物 | 学习成本 | 包生态 | 可复现性 |
| --- | --- | --- | --- | --- | --- |
| Buildroot | 嵌入式/固件，一次构建出完整镜像 | rootfs + 内核 + 镜像 | 低 | 中（约 2000+ 包，可自建） | 高（固定版本 + 配置即代码） |
| Yocto / Poky | 大型嵌入式产品，BSP 与分层 | 镜像、SDK、包源 | 高 | 高（OpenEmbedded 层） | 高（但构建重、配置复杂） |
| LFS | 教学与完全掌控 | 从源码手工装出的系统 | 很高 | 无（全部自己编） | 中（步骤固定，但版本需自行锁定） |
| Debian live-build | 基于 Debian 的可启动系统 | live ISO | 低 | 极高（Debian 仓库） | 中（依赖仓库快照） |
| Alpine | 极小体积的通用发行版 | rootfs / ISO / 容器镜像 | 低 | 中（apk） | 高（版本固定） |
| Arch（archiso） | 滚动更新的桌面/救援系统 | ISO | 中 | 高（AUR 另算） | 低（滚动源） |
| NixOS | 声明式、可回滚的系统 | ISO / 镜像 / 配置 | 高 | 高（nixpkgs） | 很高 |
| OpenWrt | 路由器与网络设备固件 | sysupgrade 镜像 | 中 | 中（网络方向强） | 高 |

## 1. Yocto / Poky

**适合**：产品化嵌入式项目，需要 BSP 分层、多个硬件型号、SDK 交付、长期维护和 CVE 跟踪。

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

## 选型结论

| 你的目标 | 推荐 |
| --- | --- |
| 嵌入式设备固件、要小、要可控 | **Buildroot** |
| 多硬件型号、长期维护、要 BSP 与 SDK | Yocto |
| 想彻底理解 Linux 组成 | LFS |
| 基于 Debian 生态做可启动系统 | live-build |
| 极小容器/边缘 rootfs | Alpine |
| 最新软件的桌面/救援盘 | Arch |
| 声明式、可回滚的系统 | NixOS |
| 路由器/网关 | OpenWrt |

判断顺序建议：

1. 是否需要「一次性产出完整镜像」→ 是则 Buildroot 或 Yocto。
2. 是否需要多机型、包级增量升级、SDK 交付 → 是则 Yocto。
3. 是否可以接受 Debian/Arch 的体积与生态锁定 → 是则直接用现成发行版定制，不必自建。
4. 是否需要声明式与回滚 → NixOS。

## 验证清单

- [ ] 能用一句话说清每个方案的定位与代价
- [ ] 至少实际跑通一个非 Buildroot 路线的最小示例
- [ ] 选型结论能对应到具体需求（体积、维护周期、硬件数量、团队技能）

## 版本升级影响

本章各命令的版本敏感点：

- Yocto 的分支标签与 `poky` 结构随版本变化，以 release 说明为准。
- Alpine 的版本号（如 `v3.21`）需替换为当前稳定分支。
- archiso 的 profile 路径与 `profiledef.sh` 字段随版本调整。
- OpenWrt 的 feeds 与 target 名称随版本变化。
