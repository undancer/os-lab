# 05 启动链与磁盘镜像

## 目标

把 Buildroot 产物打包成 x86_64 节点可启动的磁盘镜像：GPT 分区、UEFI 引导、只读根，并说清当前 demo 距离节点镜像还差哪几步。完成后你能判断一个镜像是否具备节点启动条件，以及如何用 genimage 接上分区与启动项。

## 前置条件

- 已完成 [03-kernel.md](03-kernel.md) 与 [04-rootfs.md](04-rootfs.md)。
- 节点启动方式已明确：x86_64 节点走 UEFI（GRUB 或 systemd-boot）；U-Boot 与 SD 卡属于跨架构移植路径（第 06 章）。
- 当前仓库状态：`demo/images` 产出 128 MiB ext4 `disk.img`，内含 `/boot/bzImage`、`/boot/initrd.cpio.gz`，**没有分区表与 bootloader**；QEMU 验证走 `-kernel`。细节见 [demo/README.md](../demo/README.md)。

## 1. 启动链

x86_64 节点的目标启动链：

```text
上电
 └─> UEFI 固件
      └─> ESP 中的启动器（GRUB / systemd-boot）
           └─> 内核 + initramfs（命令行含 root=PARTUUID=... ro）
                └─> 只读根分区（A/B 中的一份）
                     └─> /sbin/init（systemd 或 BusyBox init）
```

排查时先确认停在哪一级：

- 完全没有输出 → 固件启动项、串口或 IPMI 控制台重定向。
- 有启动器输出但没有内核 → ESP 里的内核路径、启动项名称、`root=`。
- 内核日志停在 `Waiting for root device` → 存储驱动、`root=`、分区表。
- 进入 init 后失败 → 只读根的 `/var` 处理、服务依赖（见 [04-rootfs.md](04-rootfs.md)）。

当前 demo 与节点镜像的差距：

| 能力 | demo 现状 | 节点镜像需要 |
| --- | --- | --- |
| 分区表 | 无，整盘 ext4 | GPT + ESP |
| bootloader | 无 | GRUB 或 systemd-boot |
| 根分区 | 单份 ext4 | 只读根，A/B 两份 |
| 内核命令行 | QEMU `-append` | 启动器配置，`PARTUUID` |
| 更新 | 无 | 写入备用分区、校验后切换 |

## 2. QEMU 直接加载内核（验证基线）

`qemu_x86_64_defconfig` 的 `start-qemu.sh` 用 `-kernel` 直接加载内核，跳过 bootloader。这是验证工具链与根文件系统的基线，不代表节点启动路径；节点镜像必须经过 UEFI 启动器。

## 3. x86_64 节点的启动器与 UEFI

### 3.1 启动器选型

| 启动器 | 启动方式 | 说明 |
| --- | --- | --- |
| GRUB2 | UEFI（也支持 BIOS） | 配置灵活，支持菜单、多内核与 `PARTUUID`；Buildroot 提供 x86_64-efi 目标（`BR2_TARGET_GRUB2`、`BR2_TARGET_GRUB2_X86_64_EFI`，以 `menuconfig` 实际选项为准） |
| systemd-boot | 仅 UEFI | 配置简单，依赖 systemd；是否随所用 Buildroot 版本的 systemd 提供 target 支持，以该版本实际包为准 |

当前 demo 未接入任何启动器，下面的 ESP 内容与启动项属于节点镜像的目标形态。

### 3.2 ESP 里放什么

- 启动器：`EFI/BOOT/BOOTX64.EFI`（Buildroot GRUB2 target 的默认输出路径），或安装到自定义路径后由 UEFI 启动项指向。
- 内核与 initramfs：可以放 ESP，也可以放独立 boot 分区；只读根场景要保证启动时命令行固定。
- 内核命令行：`root=PARTUUID=<根分区 UUID> ro`，A/B 切换时只改 `PARTUUID` 或启动项。
- 安全启动：需要签名的启动器与内核，签名流程不在本章范围。

### 3.3 跨架构移植：U-Boot（非主线）

以下内容只在把系统移植到 ARM/RISC-V 板卡时使用，x86_64 节点不需要。

```text
Bootloaders -> U-Boot
  [*] U-Boot
      U-Boot board name                 -> myboard
      U-Boot version                    -> Custom version / 指定版本
      U-Boot configuration              -> 使用 board defconfig 或自定义配置
      [*] Build U-Boot for target       # 需要 dtc 时勾选
      U-Boot binary format              -> 按板型选择
```

对应关键配置：

```text
BR2_TARGET_UBOOT=y
BR2_TARGET_UBOOT_BOARDNAME="myboard"
BR2_TARGET_UBOOT_CUSTOM_VERSION=y
BR2_TARGET_UBOOT_CUSTOM_VERSION_VALUE="2025.01"
BR2_TARGET_UBOOT_NEEDS_DTC=y
```

- `BR2_TARGET_UBOOT_BOARDNAME` 对应 U-Boot 源码 `configs/<name>_defconfig`，填板名。
- `BR2_TARGET_UBOOT_FORMAT_*` 随板型出现，决定产出 `u-boot.bin`、`u-boot.imx` 等。
- 需要交互式调整：`make uboot-menuconfig`；固化用 `make uboot-update-defconfig`。

产物在 `output/images/u-boot.*`。

## 4. 用 genimage 生成节点磁盘镜像

`genimage` 根据配置描述分区表和文件布局，输出单个磁盘镜像。当前 demo 还没有接入这一步。

### 打开相关选项

```text
Host utilities -> [*] host genimage
Filesystem images -> ext2/3/4 root filesystem
  [*] ext4
  (1G) exact size                            # BR2_TARGET_ROOTFS_EXT2_SIZE
```

```text
BR2_PACKAGE_HOST_GENIMAGE=y
BR2_TARGET_ROOTFS_EXT2=y
BR2_TARGET_ROOTFS_EXT2_4=y
BR2_TARGET_ROOTFS_EXT2_SIZE="1G"
```

### 挂接 post-image 脚本

```text
BR2_ROOTFS_POST_IMAGE_SCRIPT="support/scripts/genimage.sh"
BR2_ROOTFS_POST_SCRIPT_ARGS="-c $BR2_EXTERNAL/board/x86_64-node/genimage.cfg"
```

`support/scripts/genimage.sh` 是 Buildroot 自带的通用包装脚本，负责调用 host 版 genimage。

### genimage 配置（GPT + ESP + A/B 根）

```text
image efi.vfat {
	vfat {
		file EFI/BOOT/BOOTX64.EFI { image = "efi-part/EFI/BOOT/bootx64.efi" }
		file EFI/BOOT/grub.cfg { image = "efi-part/EFI/BOOT/grub.cfg" }
		file bzImage { image = "bzImage" }
		file initrd.cpio.gz { image = "initrd.cpio.gz" }
	}
	size = 64M
}

image node.img {
	hdimage {
		partition-table-type = "gpt"
	}

	partition esp {
		partition-type-uuid = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
		image = "efi.vfat"
	}

	partition root-a {
		partition-type-uuid = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
		image = "rootfs.ext4"
	}

	partition root-b {
		partition-type-uuid = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
		image = "rootfs.ext4"
	}
}
```

要点：

- `image` 中的路径相对 `output/images/`，必须是实际存在的产物；GRUB2 的 x86_64-efi target 产出 `efi-part/EFI/BOOT/bootx64.efi` 与 `grub.cfg`。
- `file` 可以把产物在 ESP 内放到指定路径；ESP 用 FAT32，类型 GUID 是 EFI System Partition，启动器路径要与 UEFI 启动项对应。
- 上面 `root-a` 与 `root-b` 先引用同一份 `rootfs.ext4`，只是布局占位；真正的 A/B 需要两份可独立写入的镜像，或更新时把新镜像写入备用分区。
- 根分区只读由 `/etc/fstab` 与内核命令行 `ro` 共同保证，具体见 [04-rootfs.md](04-rootfs.md)。

## 5. 验证镜像

### 查看分区表

```bash
fdisk -l output/images/node.img
```

预期看到 GPT 与 ESP、`root-a`、`root-b` 三个分区。

### 挂载检查内容

```bash
sudo losetup -Pf --show output/images/node.img
# 记下输出的 /dev/loopX
sudo mkdir -p /mnt/node-esp /mnt/node-root
sudo mount /dev/loopXp1 /mnt/node-esp
sudo mount -o ro /dev/loopXp2 /mnt/node-root
ls /mnt/node-esp
ls /mnt/node-root
sudo umount /mnt/node-esp /mnt/node-root
sudo losetup -d /dev/loopX
```

检查点：

- ESP 里有启动器（`EFI/BOOT/BOOTX64.EFI` 或对应路径）、内核与 initramfs。
- 根分区里有 `bin/`、`etc/`、`lib/`、`sbin/`、`usr/`，`/etc/fstab` 把 `/` 挂为 `ro`。
- 启动器配置中的 `root=PARTUUID=` 与 `fdisk -l` 显示的分区 UUID 一致。

### 用 QEMU 验证整盘镜像

整盘镜像要经过 UEFI 固件启动，需要 OVMF：

```bash
qemu-system-x86_64 \
  -m 2048 \
  -bios /usr/share/OVMF/OVMF_CODE.fd \
  -drive file=output/images/node.img,format=raw,if=virtio \
  -nographic
```

OVMF 文件路径以发行版为准（部分发行版是 `OVMF_CODE_4M.fd`）。没有 bootloader 的镜像（例如当前 demo 的 `disk.img`）仍可用第 01 章的 `-kernel` 方式只验证根文件系统与分区内容：

```bash
qemu-system-x86_64 \
  -kernel output/images/bzImage \
  -drive file=output/images/disk.img,format=raw,if=virtio \
  -append "root=/dev/vda rw console=ttyS0" \
  -nographic
```

## 6. 写入节点磁盘或 U 盘

```bash
lsblk                              # 确认目标设备，务必核对容量与型号
sudo dd if=output/images/node.img of=/dev/sdX bs=4M conv=fsync status=progress
sync
```

警告：

- `of=` 写错会覆盖宿主机磁盘或节点数据盘。执行前用 `lsblk` 反复确认。
- 不要写分区（`/dev/sdX1`），要写整盘（`/dev/sdX` 或 `/dev/nvme0n1`）。
- 节点上通过串口、IPMI 或显示器观察启动；串口控制台通常是 115200 8N1，需与内核 `console=` 一致。

## 7. 验证清单

- [ ] `output/images/` 中存在 `node.img`
- [ ] `fdisk -l node.img` 显示 GPT 与 ESP、`root-a`、`root-b`
- [ ] ESP 可挂载，包含启动器、内核与 initramfs
- [ ] 根分区以只读方式挂载，`/var`、`/tmp` 按预期使用 tmpfs 或独立分区
- [ ] 启动器配置的 `root=PARTUUID=` 与实际分区一致
- [ ] QEMU（OVMF）能启动到登录提示；当前 demo 至少能用 `-kernel` 验证 rootfs
- [ ] 写入节点系统盘后能正常启动，`cat /proc/cmdline` 符合预期
- [ ] （跨架构移植）`u-boot.*` 存在，且板卡能从对应介质启动

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| genimage 报文件不存在 | `file`/`files` 中的产物名与实际不符 | `ls output/images/` 对照 |
| QEMU 进入 UEFI shell 或找不到启动项 | ESP 缺启动器或路径不匹配 | 检查 `EFI/BOOT/BOOTX64.EFI` 与固件启动顺序 |
| 节点完全没有控制台输出 | `console=`、串口重定向或 IPMI 配置不对 | 检查内核命令行与物理/虚拟控制台设置 |
| 启动器有输出但内核不启动 | 内核路径、启动项或 `root=` 错误 | 在启动器里确认路径，核对 `PARTUUID` |
| 内核停在 `Waiting for root device` | 存储驱动未内建或 `root=` 错误 | 把 NVMe/virtio 驱动设为 `=y`，改用 `PARTUUID` |
| 只读根下服务启动失败 | 服务需要写 `/etc` 或 `/var` | 按 [04-rootfs.md](04-rootfs.md) 挂 tmpfs 或独立分区 |
| QEMU 能启动、节点不能 | 固件、设备名或分区布局差异 | 核对 UEFI 启动项、NVMe 设备名与分区 UUID |
| 分区表损坏 | 写到了分区而非整盘 | 重新对整盘 `dd` |

## 版本升级影响

- `genimage` 配置语法稳定；升级后确认 `support/scripts/genimage.sh` 的参数未变。
- GRUB2 的 target 选项与模块列表随 Buildroot 版本变化，以 `menuconfig` 实际选项为准。
- GPT 与 ESP 的类型 GUID 不随 Buildroot 变化；A/B 布局、启动项与升级策略由项目自己维护。
- 跨架构移植时，U-Boot 版本与板级 defconfig 强相关（第 06 章）。
