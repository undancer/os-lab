# 01 Buildroot 最小系统

## 目标

用官方 `qemu_x86_64_defconfig` 构建一个最小 Linux 系统，在 QEMU 中启动并登录。完成后你会得到：

- 内核 `bzImage`
- 根文件系统 `rootfs.ext2`
- 一个可直接运行的启动脚本

这也是后续所有定制的基线配置，出了问题可以随时回到这里重新开始。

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

可以看到这套配置的基本形态：x86_64、Linux 内核、ext2 根文件系统、BusyBox init、串口 getty。

## 3. 编译

```bash
make -j"$(nproc)"
```

首次编译会下载并构建交叉工具链、内核、BusyBox 与根文件系统，耗时较长；之后再改单个包时是增量编译。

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
| `start-qemu.sh` | 官方生成的 QEMU 启动脚本 |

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

脚本内部使用 `-kernel`、`-drive file=rootfs.ext2` 和串口控制台。启动后会出现登录提示：

```text
Welcome to Buildroot
buildroot login:
```

输入 `root`，默认**无密码**，直接回车即可进入 shell。

如果脚本没有启用 KVM（例如在虚拟机里跑），QEMU 会退回 TCG 软件模拟，速度会慢一些。是否启用 KVM 由脚本里的 `-enable-kvm` 参数决定，可以打开脚本按注释调整。确认宿主是否可用的判断：

```bash
ls -l /dev/kvm
```

## 6. 验证系统

进入系统后执行：

```bash
uname -a                 # 内核版本与架构
cat /etc/os-release      # Buildroot 生成的发行版标识
cat /proc/cmdline        # 内核命令行，确认 console=ttyS0 与 root=
ip addr                  # 网络接口（默认可能只有 lo）
mount | head             # 根文件系统挂载情况
ps                     # BusyBox init 下的进程
```

退出 QEMU：

- `start-qemu.sh` 使用串口控制台时，依次按 `Ctrl-A`、再按 `X`。
- 或在系统内执行 `poweroff`。

## 7. 增量重建

```bash
make -j"$(nproc)"        # 只重建发生变化的部分
```

清空构建产物但保留下载缓存：

```bash
make clean
```

连下载缓存一起清掉（下次要重新下载）：

```bash
make distclean
```

## 验证清单

- [ ] `output/images/` 中有 `bzImage`、`rootfs.ext2`、`start-qemu.sh`
- [ ] QEMU 能启动并出现 `buildroot login:`
- [ ] `root` 可无密码登录
- [ ] `uname -a` 显示 x86_64 与 `2025.02.20` 系列的内核版本
- [ ] `cat /proc/cmdline` 中 `console=ttyS0` 存在

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 启动后无任何输出 | 控制台参数或串口重定向不对 | 检查 `start-qemu.sh` 中 `-nographic`/`console=ttyS0` |
| 内核 panic：`Unable to mount root fs` | `root=` 指向错误或 ext2 未内建 | 检查 QEMU `-append` 中的 `root=/dev/sda`，确认内核内建 ext2 |
| 登录提示反复出现 | 用户或密码配置错误 | 检查 `BR2_TARGET_GENERIC_ROOT_PASSWD` |
| 下载中断后编译失败 | 部分包未下载完整 | 重新 `make`；必要时删除 `output/build/<pkg>-<ver>` |
| `KVM: not found` 警告 | 无 KVM 权限或嵌套虚拟化未开 | 用 TCG 运行，或把用户加入 `kvm` 组 |

更多按现象索引的排查见 [09-troubleshooting.md](09-troubleshooting.md)。

## 版本升级影响

升级 Buildroot 时：

- 下载链接与目录名中的版本号全部替换。
- `qemu_x86_64_defconfig` 名称若变化，以新版本 `configs/` 目录为准。
- 内核版本、BusyBox 版本由新版本默认值决定，需要固定的写在外部树里（见 [02-buildroot-config.md](02-buildroot-config.md)）。
