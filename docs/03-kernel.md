# 03 内核定制

## 目标

把 Buildroot 默认内核变成可控的内核：固定版本、叠加配置片段、按需编译模块并自动加载，并确认内核命令行正确。设备树只在跨架构移植时需要，本章把它标为移植参考。

## 前置条件

- 已完成 [02-buildroot-config.md](02-buildroot-config.md)，外部树可用。
- 主线目标是 x86_64 服务器节点；下文路径以验证基线的 `$BR2_EXTERNAL/board/qemu-x86_64/` 为例。

## 1. 内核从哪里来

`Kernel` 菜单下决定内核来源的选项：

| 选项 | 用途 |
| --- | --- |
| `BR2_LINUX_KERNEL` | 启用内核构建（不启用则用外部预编译内核） |
| `BR2_LINUX_KERNEL_LATEST_VERSION` | 使用 Buildroot 记录的默认版本 |
| `BR2_LINUX_KERNEL_CUSTOM_VERSION` | 指定 kernel.org 上的版本号 |
| `BR2_LINUX_KERNEL_CUSTOM_TARBALL` | 指定内核源码 tarball URL |
| `BR2_LINUX_KERNEL_CUSTOM_GIT` | 从 git 仓库拉取 |
| `BR2_LINUX_KERNEL_CUSTOM_LOCAL` | 使用本地内核源码目录 |

要固定版本，二选一：

```text
Kernel -> Kernel version -> Custom version
Kernel -> Kernel version -> Custom version -> 6.12.x
```

或直接在外部树的 defconfig 中写：

```text
BR2_LINUX_KERNEL_CUSTOM_VERSION=y
BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="6.12.30"
```

具体版本号以 kernel.org 上存在的稳定版本为准；这里不写「latest」，避免不同时间构建出不同结果。

## 2. 内核配置的三种方式

`Kernel -> Kernel configuration` 下有：

| 方式 | 选项 | 适用 |
| --- | --- | --- |
| 使用内核自带 defconfig | `BR2_LINUX_KERNEL_USE_DEFCONFIG` | 先用 `x86_64_defconfig`、`defconfig` 等起步 |
| 使用完整自定义配置 | `BR2_LINUX_KERNEL_USE_CUSTOM_CONFIG` | 已有完整 `.config`，要求完全可控 |
| 使用架构默认配置 | `BR2_LINUX_KERNEL_USE_ARCH_DEFAULT_CONFIG` | 最省事的默认值 |

### 交互式修改

```bash
cd "$BR2"
make linux-menuconfig
```

它打开的是内核自己的 Kconfig 界面（按键与 Buildroot 的 `menuconfig` 相同）。修改后退出保存，再重编内核：

```bash
make linux-rebuild
```

注意：`linux-menuconfig` 改的是 `output/build/linux-<ver>/.config`，**不会自动写回你的 defconfig**。要把结果固化下来：

```bash
make linux-update-defconfig
```

该命令会把当前内核 `.config` 复制到 `BR2_LINUX_KERNEL_CUSTOM_CONFIG_FILE` 指定的文件。

### 用配置片段做增量定制（推荐）

完整 `.config` 与内核版本强绑定，升级内核时几乎必然冲突。更稳的做法是只维护差异片段：

```text
Kernel -> Additional configuration fragment files
BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES="$BR2_EXTERNAL/board/qemu-x86_64/kernel.fragment"
```

片段文件内容就是普通 Kconfig 行：

```text
# 开启 cgroup v2 与常用网络能力
CONFIG_CGROUPS=y
CONFIG_CGROUP_BPF=y
CONFIG_BRIDGE=y
CONFIG_VETH=y

# 关闭不需要的调试信息，减小体积
# CONFIG_DEBUG_INFO is not set
```

合并顺序：defconfig → 片段 1 → 片段 2 → …，后面的覆盖前面的；`BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES` 中按空格分隔多个文件。

验证片段是否生效：

```bash
grep -E 'CONFIG_CGROUPS|CONFIG_BRIDGE' output/build/linux-*/.config
```

## 3. 设备树（DTS，跨架构移植参考）

x86_64 节点用 ACPI 描述硬件，不需要设备树；只有 aarch64、RISC-V 等平台移植时才必须指定正确的 DTB。主线节点不需要本节。

```text
Kernel -> Device Tree Support
  [*] Device Tree Support
      [*] Build Device Tree Blob (DTB)
          (bcm2711-rpi-4-b) Default Device Tree name   # 板级相关
```

对应配置：

```text
BR2_LINUX_KERNEL_DTS_SUPPORT=y
BR2_LINUX_KERNEL_INTREE_DTS_NAME="bcm2711-rpi-4-b"
```

自定义 DTS 放在外部树：

```text
BR2_LINUX_KERNEL_CUSTOM_DTS_PATH="$BR2_EXTERNAL/board/myboard/myboard.dts"
```

产物在 `output/images/` 下，文件名与 DTS 中 `model` 无关，取决于 DTS 文件名。

## 4. 模块与自动加载

启用模块编译：

```text
Kernel -> [*] Build kernel modules (BR2_LINUX_KERNEL_MODULES)
```

模块安装到目标系统的 `/lib/modules/<kernel-version>/`，并生成 `modules.dep`。**是否自动加载取决于 init 系统**：

### systemd

写 `/etc/modules-load.d/*.conf`（每行一个模块名），由 `systemd-modules-load.service` 在启动时加载。可以放在 overlay 里：

```text
$BR2_EXTERNAL/board/qemu-x86_64/rootfs-overlay/etc/modules-load.d/oslab.conf
```

```text
# 开机加载
dummy
```

### BusyBox init + mdev

Buildroot 不会自动加载模块，需要自己加一个 init 脚本：

```sh
#!/bin/sh
# /etc/init.d/S50modules
case "$1" in
  start)
    modprobe dummy 2>/dev/null
    ;;
  stop)
    modprobe -r dummy 2>/dev/null
    ;;
esac
```

配合 overlay 放入并确保可执行位（Buildroot 会保留 overlay 中的权限位）。

### 验证

```bash
ls /lib/modules/$(uname -r) | head
lsmod
modprobe dummy && lsmod | grep dummy
```

## 5. 内核命令行

内核命令行不写在 `.config` 里，而由启动方式提供：

- x86_64 节点：UEFI 启动器（GRUB / systemd-boot）的配置，或直接写入启动项；当前 demo 尚未接入 bootloader
- QEMU 验证基线：`start-qemu.sh` 中的 `-append "root=... console=ttyS0 ..."`
- 跨架构移植：U-Boot 的 `bootargs` 环境变量或 `boot.scr` / `extlinux.conf`

常见的两项：

```text
root=/dev/sda rw console=ttyS0,115200
```

- `root=` 必须与实际根设备一致；用 `PARTUUID=` 更稳，但需要先算出分区 UUID。
- `console=` 与节点的控制台一致；x86_64 节点和 QEMU 常用 `ttyS0`，ARM 板卡才可能是 `ttyAMA0`（移植参考）。
- 需要内核日志更详细时加 `loglevel=7 ignore_loglevel`。

把 `CONFIG_IKCONFIG_PROC=y` 编进内核后，可在目标系统查看实际生效的配置：

```bash
zcat /proc/config.gz | grep CONFIG_IKCONFIG
```

## 6. 验证清单

- [ ] `uname -r` 与配置的版本一致
- [ ] `grep 关键项 output/build/linux-*/.config` 显示片段已合并
- [ ] （仅跨架构移植）`/boot` 或 `output/images/` 中存在对应 DTB
- [ ] 启用的模块在 `/lib/modules/$(uname -r)` 中存在
- [ ] `modprobe` 可加载，或重启后 `lsmod` 能看到自动加载的模块
- [ ] `cat /proc/cmdline` 与预期一致

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 片段不生效 | 路径写错或文件使用 CRLF | 用绝对路径；`file kernel.fragment` 确认是 ASCII text |
| 改了内核配置重编却没变化 | 只改了 `output/build` 里的配置，未触发重建 | `make linux-rebuild` |
| 启动卡在 `Waiting for root device` | 缺块设备驱动或 `root=` 错误 | 把驱动编进内核（`=y`），检查 `root=` |
| DTB 未生成（跨架构移植） | 未启用 `BR2_LINUX_KERNEL_DTS_SUPPORT` 或名字拼错 | 对照 `arch/*/boot/dts/` 下的实际文件名 |
| 模块找不到 | 内核版本变化导致路径不匹配 | 确认 `/lib/modules` 目录名与 `uname -r` 完全一致 |

## 版本升级影响

- 配置片段通常可跨小版本使用；升级大版本时用 `make linux-menuconfig` 检查被移除的符号，片段中失效的 `CONFIG_*` 会被内核忽略，但应清理。
- `BR2_LINUX_KERNEL_*` 选项名在 Buildroot 大版本间可能有增删，升级后以 `make menuconfig` 中的实际选项为准。
- 自定义 DTS 需要跟随内核源码的 DTS 语法与绑定文档更新。
