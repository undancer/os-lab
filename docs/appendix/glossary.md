# 术语表

按主题分组，只保留本系列用到的概念。英文为 Buildroot 与 Linux 社区的通用写法。

## 构建体系

| 术语 | 说明 |
| --- | --- |
| Buildroot | 基于 Make 的构建系统，用一份配置一次性产出交叉工具链、内核、根文件系统与镜像；本项目用它构建 x86_64 节点镜像 |
| defconfig | 只记录与默认值差异的最小配置集，适合纳入版本控制 |
| `.config` | 当前生效的完整配置，由 defconfig 展开并叠加 menuconfig 修改 |
| `BR2_EXTERNAL` | 外部树机制，把自定义包、节点/机型配置、overlay 放在 Buildroot 源码之外 |
| package（包） | Buildroot 中描述一个软件如何下载、编译、安装的目录与 `.mk` 文件 |
| `generic-package` | 包基础设施之一，适用于自带 Makefile 的项目 |
| `autotools-package` | 适用于 autoconf/automake 项目的包基础设施 |
| `cmake-package` | 适用于 CMake 项目的包基础设施 |
| `output/build/` | 各包的源码副本与编译目录 |
| `output/host/` | 交叉工具链与宿主工具 |
| `output/staging/` | 目标 sysroot，供编译依赖使用 |
| `output/target/` | 根文件系统暂存树，最终打包进镜像 |
| `output/images/` | 最终产物：内核、rootfs、磁盘镜像（跨架构移植时才有 DTB） |
| `BR2_DL_DIR` | 所有包源码的下载缓存目录 |
| `BR2_REPRODUCIBLE` | 打开后尽量消除时间戳等不确定因素，改善可复现性 |
| post-build 脚本 | 在根文件系统生成后、打包前执行的自定义脚本 |
| post-image 脚本 | 在镜像生成后执行的自定义脚本，常用于 genimage |
| overlay（根文件系统覆盖） | 一个目录，其内容覆盖合并到 `output/target/` |
| users table | 声明目标系统用户与组的表文件，构建时由 Buildroot 创建 |
| Earthfile | Earthly 提出的构建描述文件，由 target 与容器内步骤组成，底层使用 BuildKit |
| target（Earthfile） | Earthfile 中一组构建步骤的命名单元，可被 `FROM`、`COPY`、`BUILD` 引用 |
| BuildKit | Docker 的构建引擎；EarthBuild 仍基于它，Dagger 1.0 已替换为自研引擎 |
| EarthBuild | Earthly 停止活跃维护后的社区 fork，CLI 更名为 `earth` |
| Dagger | 基于自研 DAG 引擎（1.0 起替换 BuildKit）的 CI/构建编排工具，Earthly 官方推荐的迁移方向 |
| artifact attestation | 绑定产物摘要与构建身份（仓库、commit、workflow）的来源证明，GitHub Actions 可原生生成并校验 |

## 工具链与编译

| 术语 | 说明 |
| --- | --- |
| 交叉编译 | 在宿主架构上编译目标架构的程序 |
| 工具链 | 编译器、汇编器、链接器、C 库与头文件的集合 |
| sysroot | 目标系统的头文件与库根目录，交叉编译时使用 |
| musl / glibc / uClibc-ng | 可选的 C 库；musl 体积小，glibc 兼容性最好 |
| ABI | 应用二进制接口，决定调用约定与浮点参数传递方式 |
| ccache | 编译器缓存，加速重复编译 |
| host / target | host 指构建机，target 指目标设备 |

## 内核与启动

| 术语 | 说明 |
| --- | --- |
| bzImage / zImage / Image | 不同架构与压缩形态的内核镜像 |
| UEFI | x86_64 节点的固件接口，从 ESP 加载启动器与内核 |
| ESP | GPT 磁盘上的 EFI 系统分区（FAT），存放 bootloader、内核与 initramfs |
| GRUB / systemd-boot | x86_64 节点常用的启动器；U-Boot 主要用于 ARM/RISC-V 板卡 |
| ACPI | x86_64 的硬件描述方式，对应 ARM/RISC-V 上的设备树 |
| DTS / DTB | 设备树源文件与编译后的二进制，描述硬件拓扑；跨架构移植时需要 |
| 内核命令行（cmdline） | 启动时传给内核的参数，如 `root=`、`console=` |
| initramfs | 启动早期加载到内存的临时根文件系统，用于挂载真实根 |
| init | 用户空间第一个进程，BusyBox init 或 systemd |
| getty | 在串口或终端上提供登录提示的程序 |
| mdev / udev | 动态管理 `/dev` 设备的机制 |
| U-Boot | 常用开源 bootloader，负责加载内核与 DTB |
| SPL | 二级程序加载器，U-Boot 在受限 BootROM 环境下的第一阶段 |
| BootROM | SoC 内置的只读启动代码，决定从何处加载引导程序 |
| bootargs | U-Boot 传给内核的启动参数 |
| extlinux.conf / boot.scr | U-Boot 支持的启动配置形式 |

## 镜像与存储

| 术语 | 说明 |
| --- | --- |
| rootfs | 根文件系统 |
| genimage | 根据配置生成磁盘镜像的宿主工具 |
| 分区表 | 磁盘上描述分区位置与类型的结构（MBR/GPT） |
| PARTUUID | 分区的唯一标识，可用于稳定的 `root=` 参数 |
| squashfs | 只读压缩文件系统，常用于只读根与固件 |
| overlayfs | 联合文件系统，可在只读底层上叠加可写层 |
| 只读根 | 根文件系统以只读方式挂载，运行时数据写入 tmpfs 或独立分区 |
| live ISO | 可直接从 U 盘/光盘启动、不安装即可运行的系统镜像 |

## 其他路线

| 术语 | 说明 |
| --- | --- |
| Yocto / Poky | 元数据驱动、面向嵌入式与产品化的构建系统，Poky 是其参考发行版 |
| OpenEmbedded | Yocto 使用的配方（recipe）与层（layer）生态 |
| LFS | Linux From Scratch，从源码手工构建系统的教学项目 |
| live-build | Debian 的可启动镜像构建工具 |
| archiso | Arch Linux 的 ISO 构建工具 |
| NixOS | 基于 Nix 的声明式 Linux 发行版，支持系统代际回滚 |
| OpenWrt | 面向路由器与网络设备的发行版与构建系统 |
| apk | Alpine 的包管理器 |
| k3os | Rancher 发起的 k3s 专用 OS，已停止维护，由 Elemental 接替 |
| dapper | Rancher 的容器化构建包装器，k3os 的 Makefile 目标都经由它执行 |
| 不可变 OS（immutable OS） | 根文件系统只读、系统更新以整镜像或 A/B 分区切换完成的系统 |
| A/B 更新 | 保留两份系统分区，更新写入备用分区，启动成功后再切换 |
| Ignition / Butane | Fedora CoreOS、Flatcar 等的声明式首次启动配置格式与生成工具 |
| air-gap 镜像 | 离线预置的容器镜像包，k3s 放在 `/var/lib/rancher/k3s/agent/images/` 下使用 |
