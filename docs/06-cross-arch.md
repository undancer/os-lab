# 06 跨架构验证与移植参考

## 目标

主线交付是 x86_64 服务器节点；本章用于验证同一套构建方法在其他架构上仍然成立：在 QEMU 中跑 aarch64 与 RISC-V，并以树莓派为例说明移植到真实板卡时需要补哪些东西。这些内容属于移植参考，不是本项目的交付目标。

## 前置条件

- 已完成 [01-buildroot-basics.md](01-buildroot-basics.md)。
- 已安装对应架构的 QEMU（见 [00-environment.md](00-environment.md)）。

## 1. aarch64（QEMU virt）

```bash
cd "$BR2"
make qemu_aarch64_virt_defconfig
make -j"$(nproc)"
ls output/images
```

产物：

| 文件 | 说明 |
| --- | --- |
| `Image` | arm64 内核镜像（未压缩） |
| `rootfs.ext4` | 根文件系统 |
| `start-qemu.sh` | 已包含 `-M virt`、CPU 型号与串口参数 |

启动：

```bash
./output/images/start-qemu.sh
```

登录 `root`，无密码。验证架构：

```bash
uname -m          # aarch64
```

### 手动启动命令的形态

脚本被删掉或需要改参数时，可以按这个结构手写：

```bash
qemu-system-aarch64 \
  -M virt \
  -cpu cortex-a53 \
  -m 512M \
  -nographic \
  -kernel output/images/Image \
  -drive file=output/images/rootfs.ext4,format=raw,if=virtio \
  -append "root=/dev/vda rw console=ttyAMA0"
```

关键点：

- `virt` 机器的串口是 `ttyAMA0`（PL011），不是 x86 的 `ttyS0`。
- 使用 `if=virtio` 时根设备是 `/dev/vda`。
- `-cpu cortex-a53` 只是通用选择；需要验证特定指令集时换成对应 CPU 型号。

## 2. RISC-V 64（QEMU virt）

```bash
cd "$BR2"
make qemu_riscv64_virt_defconfig
make -j"$(nproc)"
./output/images/start-qemu.sh
```

验证：

```bash
uname -m          # riscv64
cat /proc/cpuinfo | head
```

要点：

- 需要 `qemu-system-riscv64`（Debian/Ubuntu 在 `qemu-system-misc` 包中）。
- 串口通常是 `ttyS0`，根设备是 `/dev/vda`。
- RISC-V 的软件包支持不如 x86/ARM 完整，遇到缺包时先查 Buildroot 该版本的 `package/` 与上游支持情况，不要假定存在。

## 3. 树莓派（板级移植示例，非目标平台）

Buildroot 2025.02 提供以下 defconfig（以 `configs/` 目录实际文件为准）：

| 板型 | defconfig |
| --- | --- |
| 树莓派 4 B / 400 / CM4 | `raspberrypi4_64_defconfig`（64 位）、`raspberrypi4_defconfig`（32 位） |
| 树莓派 5 | `raspberrypi5_defconfig` |
| 树莓派 3 / Zero 2 W（64 位） | `raspberrypi3_64_defconfig`、`raspberrypi0_2w_64_defconfig`（名称以 `configs/` 目录为准） |

### 构建

```bash
cd "$BR2"
make raspberrypi4_64_defconfig
make -j"$(nproc)"
ls -lh output/images/sdcard.img
```

这些 defconfig 已经内置：

- 板级固件与 `config.txt`（通过 `BR2_PACKAGE_RPI_FIRMWARE`）
- 对应 DTB
- post-image 脚本生成 `sdcard.img`
- 串口与根分区参数

所以通常不需要自己写 genimage 配置，直接写卡即可。

### 写卡与首次启动

```bash
lsblk
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
sync
```

串口或 HDMI 观察启动；默认串口 115200。登录 `root`（未改密码时无密码）。

### 常用板级定制点

```text
Target packages -> Hardware handling -> rpi-firmware
  ├── bootcode.bin
  ├── start*.elf
  ├── firmware files
  └── config.txt 内容（通过 BR2_PACKAGE_RPI_FIRMWARE_CONFIG_FILE）
```

- **config.txt**：HDMI 分辨率、UART 启用、超频、`dtoverlay`。
- **cmdline.txt**：内核命令行，根分区设备名（板子上通常是 `/dev/mmcblk0p2`）。
- **overlay**：把 `config.txt`、`cmdline.txt` 放进外部树统一管理，避免改 Buildroot 源码。

## 4. 机型适配清单

### 4.1 x86_64 服务器节点（主线）

节点不需要设备树与 bootloader 烧录偏移，重点是 UEFI 与镜像布局：

1. **固件**：UEFI 启动项、安全启动策略、串口或 IPMI 控制台重定向。
2. **存储**：NVMe / SATA 驱动，`root=` 使用 `PARTUUID` 或 `/dev/disk/by-uuid`。
3. **网络**：网卡驱动与固件（如需要），节点首批启动依赖的网络配置。
4. **分区**：GPT + ESP，根分区只读，A/B 双分区与回滚策略（见 [05-boot-image.md](05-boot-image.md)）。
5. **内核**：容器运行时与 k3s 需要的 cgroup、overlayfs、网络选项。

当前仓库的 demo 只产出 ext4 根文件系统镜像，上述启动链与 A/B 布局尚未实现。

### 4.2 跨架构板卡（移植参考）

拿到一块新板，按顺序确认：

1. **架构与 ABI**：`Target options` 中 CPU 型号、浮点 ABI 与工具链匹配。
2. **内核**：该板的内核 defconfig 与 DTS 在源码中的名字；主线内核是否支持。
3. **bootloader**：BootROM 要求什么格式（`.imx`、`.kwb`、`.bin`）、烧到哪个偏移。
4. **存储**：eMMC / SD / NAND / SPI Flash，对应驱动必须内建。
5. **串口**：调试 UART 的引脚与设备名、波特率。
6. **网络**：PHY 驱动、设备树中的 MAC 配置。
7. **电源与时钟**：PMIC、regulator、clock 驱动。
8. **显示与输入**（若需要）：framebuffer/DRM、触摸屏驱动。

这些信息应来自板级原理图与 SoC 数据手册，不能靠猜。

## 5. 验证清单

- [ ] aarch64：`uname -m` 为 `aarch64`，QEMU 能登录
- [ ] RISC-V：`uname -m` 为 `riscv64`，QEMU 能登录
- [ ] （移植参考）树莓派：`sdcard.img` 写入后板卡能从串口/HDMI 启动
- [ ] 目标系统 `cat /proc/cpuinfo` 与架构/机型一致
- [ ] 网络、存储、控制台至少各验证一次

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| aarch64 启动无输出 | 控制台写成 `ttyS0` | 改为 `ttyAMA0` |
| RISC-V 启动后 rootfs 挂不上 | 根设备名不对 | 改为 `/dev/vda`，确认 virtio 驱动内建 |
| 树莓派黑屏无串口 | `config.txt` 未启用 UART | 在 config.txt 加 `enable_uart=1` |
| 树莓派能启动但网络不通 | 缺 DHCP 客户端或接口名变化 | 选择 `dhcpcd`/`udhcpc`，用 `ip link` 查接口名 |
| 新板内核 panic | DTB 与板子不匹配 | 核对 DTS、内存大小、串口节点 |
| 交叉编译找不到头文件 | 包使用了宿主路径 | 检查包 `.mk` 是否正确使用 `$(TARGET_CONFIGURE_OPTS)` |

## 版本升级影响

- QEMU defconfig 名称与 board 目录随版本可能新增或重命名，升级后先 `ls configs/ | grep qemu`。
- 板卡 defconfig 会跟随内核与固件版本更新；自定义内容应放在外部树，避免每次升级手工合并。
- RISC-V 支持面逐版本扩大，升级后重新评估之前缺失的包是否已可用。
