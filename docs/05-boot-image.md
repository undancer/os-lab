# 05 启动链与磁盘镜像

## 目标

理解从加电到进入用户空间的完整启动链，把 Buildroot 产物打包成可烧录镜像：分区表正确、bootloader 能加载内核、内核能挂上根文件系统。

## 前置条件

- 已完成 [03-kernel.md](03-kernel.md) 与 [04-rootfs.md](04-rootfs.md)。
- 目标板或 QEMU 的启动方式已明确（U-Boot / 板载固件直载 / UEFI）。

## 1. 启动链

```text
上电
 └─> ROM / 板载固件（树莓派 VideoCore、i.MX BootROM 等）
      └─> SPL / 二级引导（可选）
           └─> U-Boot
                └─> 读取 boot 分区：内核 Image/zImage/bzImage + DTB + bootargs
                     └─> 内核挂载 rootfs
                          └─> /sbin/init（BusyBox init 或 systemd）
```

每一环都可能成为「板子不亮」的原因。排查时先确认串口有哪一级的输出：

- 完全没有字符 → 供电、串口接线、波特率、bootloader 是否烧对。
- 有 U-Boot 输出但无内核输出 → boot 分区文件、`bootargs`、DTB 不匹配。
- 有内核日志但停在 `Waiting for root device` → 存储驱动、`root=`、分区表。

## 2. QEMU 不需要 bootloader

`qemu_x86_64_defconfig` 通过 `start-qemu.sh` 中的 `-kernel` 直接加载内核，跳过 bootloader。这也是第 01 章能最快跑起来的原因。真实硬件通常需要 U-Boot（或板载固件直接读内核）。

## 3. 启用 U-Boot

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

说明：

- `BR2_TARGET_UBOOT_BOARDNAME` 对应 U-Boot 源码 `configs/<name>_defconfig`，填的是板名，不是 `_defconfig`。
- `BR2_TARGET_UBOOT_FORMAT_*` 系列随板型出现（如 `FORMAT_IMX`、`FORMAT_KWK`），决定产出 `u-boot.bin`、`u-boot.imx`、`u-boot.kwb` 等。
- 需要交互式调整 U-Boot 配置：`make uboot-menuconfig`；把结果固化用 `make uboot-update-defconfig`。

产物在 `output/images/u-boot.*`。

## 4. 用 genimage 生成 SD 卡镜像

`genimage` 根据一份配置描述分区表和文件布局，输出单个磁盘镜像。

### 打开相关选项

```text
Host utilities -> [*] host genimage
Host utilities -> [*] host u-boot tools        # 需要 mkimage 时
Filesystem images -> ext2/3/4 root filesystem  # 根文件系统
  (512M) exact size                            # BR2_TARGET_ROOTFS_EXT2_SIZE
```

```text
BR2_PACKAGE_HOST_GENIMAGE=y
BR2_TARGET_ROOTFS_EXT2=y
BR2_TARGET_ROOTFS_EXT2_SIZE="512M"
```

### 挂接 post-image 脚本

```text
BR2_ROOTFS_POST_IMAGE_SCRIPT="support/scripts/genimage.sh"
BR2_ROOTFS_POST_SCRIPT_ARGS="-c $BR2_EXTERNAL/board/myboard/genimage.cfg"
```

`support/scripts/genimage.sh` 是 Buildroot 自带的通用包装脚本，负责调用 host 版 genimage。

### genimage 配置示例

```text
image boot.vfat {
	vfat {
		files = {
			"Image",
			"myboard.dtb"
		}
	}
	size = 64M
}

image sdcard.img {
	hdimage {
	}

	partition boot {
		partition-type = 0xC
		bootable = "true"
		image = "boot.vfat"
	}

	partition rootfs {
		partition-type = 0x83
		image = "rootfs.ext4"
	}
}
```

要点：

- `files` 中的文件名相对 `output/images/`，必须是实际存在的产物。
- `boot.vfat` 大小要能装下内核、DTB、可能的 boot.scr / extlinux。
- 根文件系统分区不需要写 `size`，genimage 会按镜像文件大小分配。
- 分区类型 `0xC` 是 FAT32 LBA，`0x83` 是 Linux。

构建完成后：

```bash
ls -lh output/images/sdcard.img
```

## 5. 验证镜像

### 查看分区表

```bash
fdisk -l output/images/sdcard.img
```

预期能看到两个分区及起始扇区。

### 挂载检查内容

```bash
sudo losetup -Pf --show output/images/sdcard.img
# 记下输出的 /dev/loopX
sudo mkdir -p /mnt/oslab-boot /mnt/oslab-root
sudo mount /dev/loopXp1 /mnt/oslab-boot
sudo mount /dev/loopXp2 /mnt/oslab-root
ls /mnt/oslab-boot
ls /mnt/oslab-root
sudo umount /mnt/oslab-boot /mnt/oslab-root
sudo losetup -d /dev/loopX
```

检查点：

- boot 分区里有内核、DTB。
- 根分区里有 `bin/`、`etc/`、`lib/`、`sbin/`、`usr/`。
- 根分区中的 `/etc/fstab`、`/etc/inittab`（BusyBox）或 systemd unit 符合预期。

### 用 QEMU 验证整盘镜像

整盘镜像直接启动要求镜像里包含 bootloader。没有 bootloader 时，可以用 `-kernel` 加载内核、把整盘镜像当硬盘，验证分区与根文件系统：

```bash
qemu-system-x86_64 \
  -kernel output/images/bzImage \
  -drive file=output/images/sdcard.img,format=raw \
  -append "root=/dev/sda2 rw console=ttyS0" \
  -nographic
```

ARM 目标：

```bash
qemu-system-aarch64 -M virt -cpu cortex-a53 -nographic \
  -kernel output/images/Image \
  -drive file=output/images/sdcard.img,format=raw,if=virtio \
  -append "root=/dev/vda2 rw console=ttyAMA0"
```

注意 QEMU 中根设备名与真实板子不同（`/dev/sda2`、`/dev/vda2` vs `/dev/mmcblk0p2`），`root=` 需要匹配，或者用 `PARTUUID`。

## 6. 写入 SD 卡

```bash
lsblk                              # 确认目标设备，务必核对容量与型号
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
sync
```

警告：

- `of=` 写错会覆盖宿主机磁盘。执行前用 `lsblk` 反复确认。
- 不要写分区（`/dev/sdX1`），要写整盘（`/dev/sdX`）。
- 写完重新插拔，用 `lsblk` 确认分区出现。

### 串口观察启动

```bash
sudo picocom -b 115200 /dev/ttyUSB0
# 退出：Ctrl-A 再按 Ctrl-X（picocom）
```

树莓派等板子的波特率、UART 名称以板级文档为准。

## 7. 验证清单

- [ ] `output/images/` 中存在 `u-boot.*`（使用 U-Boot 时）
- [ ] `fdisk -l sdcard.img` 分区数量与类型正确
- [ ] boot 分区可挂载且包含内核与 DTB
- [ ] root 分区可挂载且包含完整根文件系统
- [ ] 整盘镜像能在 QEMU 中启动到登录提示（或真实板子串口启动）
- [ ] 板子启动后 `cat /proc/cmdline` 的 `root=` 与实际设备一致

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| genimage 报文件不存在 | `files` 中的产物名与实际不符 | `ls output/images/` 对照 |
| 镜像写入后板子无反应 | bootloader 未放到正确偏移 | 查板级文档的烧录偏移与格式 |
| U-Boot 有输出但内核不启动 | `bootargs`/`bootcmd` 错误或 DTB 不匹配 | 在 U-Boot 中 `printenv`，手动 `fatload` 验证 |
| 内核停在 `Waiting for root device` | `root=` 错、存储驱动未内建 | 改 `root=`，把 MMC/virtio 驱动设为 `=y` |
| 分区表损坏 | 写到了分区而非整盘 | 重新对整盘 `dd` |
| QEMU 中能启动、板子上不能 | 设备名或 DTB 差异 | 用 `PARTUUID` 或按板级设备名调整 |

## 版本升级影响

- U-Boot 版本与板级 defconfig 强相关，升级 Buildroot 后先看该板 defconfig 是否仍存在。
- `genimage` 配置语法稳定；升级后确认 `support/scripts/genimage.sh` 的参数未变。
- 分区类型与偏移由板级 BootROM 决定，不随 Buildroot 版本变化，但会随板型变化。
