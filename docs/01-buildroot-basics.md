# 01 Buildroot 最小系统

## 目标

用官方 `qemu_x86_64_defconfig` 构建一个最小 Linux 系统，在 QEMU 中启动并登录。完成后你会得到：

- 内核 `bzImage`
- 根文件系统 `rootfs.ext2`
- 一个可直接运行的启动脚本

本章的 `qemu_x86_64_defconfig` 是**验证基线**，不是本项目的目标配置。目标平台是 x86_64 服务器节点，节点配置应放在外部树中维护（第 02 章）；这里保留 QEMU 基线是为了快速验证工具链、内核与根文件系统是否正常，出了问题可以随时回到这里重新开始。

## 前置条件

- 已完成 [00-environment.md](00-environment.md)，依赖齐全。
- `$WORK` 已创建，磁盘空间充足。

## 1. 获取固定版本的 Buildroot

```bash
cd "$WORK"
wget https://buildroot.org/downloads/buildroot-2025.02.20.tar.xz
wget https://buildroot.org/downloads/buildroot-2025.02.20.tar.xz.sign
```

校验（推荐）：签名公钥与指纹以官方下载页公布的信息为准，先导入公钥再验签：

```bash
gpg --verify buildroot-2025.02.20.tar.xz.sign buildroot-2025.02.20.tar.xz
```

至少也要记录你下载文件的 `sha256sum`，用于团队内比对：

```bash
sha256sum buildroot-2025.02.20.tar.xz | tee buildroot-2025.02.20.sha256
```

解压并进入源码目录：

```bash
tar xf buildroot-2025.02.20.tar.xz
export BR2="$WORK/buildroot-2025.02.20"
cd "$BR2"
make help
```

`make help` 会列出所有内置的 `*_defconfig` 目标和常用命令，是查配置名最快的入口。

> 也可以直接 `git clone https://gitlab.com/buildroot.org/buildroot.git` 后 `git checkout 2025.02.20`。手册中的标签形式为 `2025.02.20`。固定 tag 比跟随分支更适合复现。

## 2. 载入 QEMU x86_64 配置

```bash
make qemu_x86_64_defconfig
```

这一步只生成 `.config`，不下载也不编译。可以立即查看它选了什么：

```bash
grep -E 'BR2_(ARCH|TARGET_ROOTFS|LINUX_KERNEL|SYSTEM)' .config | head -n 40
```

它真正钉死的项比想象中多，按 2025.02.20 的 `configs/qemu_x86_64_defconfig` 核对如下：

| 项目 | 取值 | 说明 |
| --- | --- | --- |
| 内核 | 6.12.27 + `board/qemu/x86_64/linux.config` | 自定义内核配置，内建 virtio-blk/net、`CONFIG_EXT4_FS=y` |
| 根文件系统 | ext2（rev1），默认 60M | `BR2_TARGET_ROOTFS_EXT2_2r1`；容量由 `BR2_TARGET_ROOTFS_EXT2_SIZE` 控制 |
| init / `/dev` | BusyBox init，`/dev` 用 devtmpfs only | 未启用 mdev，见 [04-rootfs.md](04-rootfs.md) |
| 网络 | `eth0` 走 DHCP | `BR2_SYSTEM_DHCP="eth0"` |
| 宿主 QEMU | `BR2_PACKAGE_HOST_QEMU=y` | 首次构建会额外编译一份 QEMU |
| 下载校验 | `BR2_DOWNLOAD_FORCE_CHECK_HASHES=y` | 所有下载都必须有 hash |
| 启动脚本 | post-image 阶段生成 `start-qemu.sh` | 模板与生成逻辑在 `board/qemu/` |

## 3. 编译

```bash
make -j"$(nproc)"
```

首次编译会下载并构建交叉工具链、内核、BusyBox 与根文件系统，耗时较长；由于这份 defconfig 还选了宿主 QEMU，第一次还会一并编译 QEMU。之后再改单个包时是增量编译。

如果下载慢或需要走代理：

```bash
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
```

（地址换成你自己的代理；Buildroot 的下载器会读取这两个环境变量。）

## 4. 检查产物

```bash
ls -lh output/images
```

应包含：

| 文件 | 作用 |
| --- | --- |
| `bzImage` | 压缩的内核镜像 |
| `rootfs.ext2` | ext2 根文件系统 |
| `start-qemu.sh` | 官方 post-image 脚本生成的 QEMU 启动脚本 |

`rootfs.ext2` 的容量取 `BR2_TARGET_ROOTFS_EXT2_SIZE`，默认 60M。后续加包如果超出，`mkfs.ext2` 会失败并提示调大这个值，不是内核或 QEMU 的问题。

再看一眼根文件系统里有什么：

```bash
ls output/target
ls output/target/bin | head
```

`output/target/` 就是最终写入 `rootfs.ext2` 的暂存树，后续做 overlay 和自建包时经常需要对照它。

## 5. 启动并登录

```bash
./output/images/start-qemu.sh
```

脚本在 post-image 阶段由 `board/qemu/post-image.sh` 按 `board/qemu/x86_64/readme.txt` 里的命令行填充而成，内部使用 `-kernel`、`-drive file=rootfs.ext2,if=virtio`、`rootwait root=/dev/vda console=tty1 console=ttyS0`。注意它的默认行为：

- 不带参数：使用 `-serial stdio`，QEMU 会**打开图形窗口**，登录提示出现在窗口里，同时串口输出也回显在当前终端。
- `--serial-only`：改用 `-nographic`，完全在终端里交互，适合 SSH/无图形环境。
- `--use-system-qemu`：使用宿主的 `qemu-system-x86_64`；默认则优先用 `output/host/bin` 下 Buildroot 编出的那份。

图形窗口模式下会出现登录提示：

```text
Welcome to Buildroot
buildroot login:
```

输入 `root`，默认**无密码**，直接回车即可进入 shell。

脚本本身不带 `-enable-kvm`，默认是 TCG 软件模拟。要启用 KVM，直接把参数追加到命令行（脚本会把 `"$@"` 透传给 QEMU）：

```bash
./output/images/start-qemu.sh -enable-kvm
```

确认宿主是否可用：

```bash
ls -l /dev/kvm
```

没有 KVM 权限或嵌套虚拟化未开时继续用 TCG 即可，只是速度慢一些。

## 6. 验证系统

进入系统后执行：

```bash
uname -a                 # 内核版本与架构
cat /etc/os-release      # Buildroot 生成的发行版标识
cat /proc/cmdline        # 内核命令行，确认 console=ttyS0 与 root=
ip addr                  # 网络接口：eth0 由 DHCP 配置，另有 lo
mount | head             # 根文件系统挂载情况
ps                     # BusyBox init 下的进程
```

退出 QEMU：

- `--serial-only` 启动时，依次按 `Ctrl-A`、再按 `X`。
- 默认（图形 + 串口）模式下没有 QEMU 的串口多路复用，`Ctrl-A X` 不生效；直接关闭窗口，或在系统内执行 `poweroff`。

## 7. 增量重建

```bash
make -j"$(nproc)"        # 只重建发生变化的部分
```

清空构建产物：

```bash
make clean
```

`make clean` 删除 `output/` 下的 `build/`、`host/`、`staging/`、`target/`、`images/` 等，保留 `.config` 与下载缓存。

连配置和下载缓存一起清掉：

```bash
make distclean
```

`make distclean` 额外删除 `.config`、`output/`（默认输出目录）和 `$(TOPDIR)/dl`（默认下载目录）。两点容易踩：

- 如果把 `BR2_DL_DIR` 指到源码树之外，`distclean` 不会动那个外部缓存（见 [08-reproducible-ci.md](08-reproducible-ci.md)）。
- ccache 缓存（默认 `$HOME/.buildroot-ccache`）不属于 `output/`，`clean` 和 `distclean` 都不会清它。

## 验证清单

- [ ] `output/images/` 中有 `bzImage`、`rootfs.ext2`、`start-qemu.sh`
- [ ] QEMU 能启动并出现 `buildroot login:`
- [ ] `root` 可无密码登录
- [ ] `uname -a` 显示 x86_64 与 `6.12.27`（该 defconfig 固定的内核版本）
- [ ] `cat /proc/cmdline` 中 `console=ttyS0` 与 `root=/dev/vda` 存在
- [ ] `ip addr` 中 `eth0` 已通过 DHCP 拿到地址

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 启动后无任何输出 | 控制台参数或串口重定向不对 | 检查 `start-qemu.sh` 中 `-nographic`/`console=ttyS0`；先用 `--serial-only` 排除图形环境问题 |
| 内核 panic：`Unable to mount root fs` | `root=` 指向错误或内核缺少 ext2/ext4 支持 | 基线命令行为 `root=/dev/vda`（virtio-blk）；内核 `CONFIG_EXT4_FS=y` 且 `CONFIG_EXT4_USE_FOR_EXT2` 默认开启，ext4 驱动可直接挂 ext2 |
| `start-qemu.sh` 无图形窗口 | 传了 `--serial-only` | 去掉参数，或接受终端内交互 |
| 终端里 `Ctrl-A X` 没反应 | 默认模式没有 QEMU 串口多路复用 | 用 `--serial-only` 启动，或直接关闭窗口 / 系统内 `poweroff` |
| 登录提示反复出现 | 用户或密码配置错误 | 检查 `BR2_TARGET_GENERIC_ROOT_PASSWD` 与 `BR2_TARGET_ENABLE_ROOT_LOGIN` |
| 打包时报 `Maybe you need to increase the filesystem size` | ext2 镜像默认 60M 装不下 | 调大 `BR2_TARGET_ROOTFS_EXT2_SIZE` |
| 下载中断后编译失败 | 部分包未下载完整 | 重新 `make`；必要时删除 `output/build/<pkg>-<ver>` |
| `KVM: not found` 警告 | 无 KVM 权限或嵌套虚拟化未开 | 用 TCG 运行，或把用户加入 `kvm` 组 |

更多按现象索引的排查见 [09-troubleshooting.md](09-troubleshooting.md)。

## 版本升级影响

升级 Buildroot 时：

- 下载链接与目录名中的版本号全部替换。
- `qemu_x86_64_defconfig` 名称若变化，以新版本 `configs/` 目录为准。
- 这份 defconfig 把内核版本与内核配置写死为 `BR2_LINUX_KERNEL_CUSTOM_VERSION_VALUE="6.12.27"` 与 `board/qemu/x86_64/linux.config`；升级后先对照新版本 `configs/qemu_x86_64_defconfig` 是否换了版本或板级文件路径，再更新本章的产物与验证清单。
- 需要长期固定内核与 BusyBox 版本时，把版本项放进外部树的 defconfig（见 [02-buildroot-config.md](02-buildroot-config.md)）。
