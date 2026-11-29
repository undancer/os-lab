# 04 根文件系统定制

## 目标

可控地组织根文件系统：选择 init 与 `/dev` 管理方式、设置登录、用 overlay 注入配置、编写并集成本地软件包、做成只读根。完成后 `output/target/` 中的内容应完全符合预期。

## 前置条件

- 已完成 [02-buildroot-config.md](02-buildroot-config.md)。
- 已了解 `output/target/` 是根文件系统暂存树。

## 1. 选择 init 与 /dev 管理

```text
System configuration
├── Init system
│   ├── (X) BusyBox                 # 默认，体积小
│   ├── ( ) systemV
│   ├── ( ) OpenRC
│   ├── ( ) systemd                 # 功能全，体积大
│   ├── ( ) tini
│   ├── ( ) tiny init
│   └── ( ) Custom (none)           # 不装 init，自带
└── /dev management                 # 选择 systemd 时这一项不出现
    ├── (X) Dynamic using devtmpfs only
    ├── ( ) Dynamic using devtmpfs + mdev
    ├── ( ) Dynamic using devtmpfs + eudev
    └── ( ) Static using device table
```

对应配置项：

| 配置 | 说明 |
| --- | --- |
| `BR2_INIT_BUSYBOX` | BusyBox 自带 init，配合 `/etc/init.d/S*` 脚本 |
| `BR2_INIT_SYSV` | 独立 sysvinit（非 BusyBox），同样是 `/etc/init.d/S*` |
| `BR2_INIT_OPENRC` | OpenRC，需要 glibc 或 musl 的动态链接工具链 |
| `BR2_INIT_SYSTEMD` | systemd，使用 unit 管理服务 |
| `BR2_INIT_TINI` / `BR2_INIT_TINYINIT` | 容器或极小系统用的 init |
| `BR2_INIT_NONE` | 不安装任何 init，需自带 |
| `BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_DEVTMPFS` | 只靠 devtmpfs，**默认** |
| `BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_MDEV` | devtmpfs + BusyBox mdev |
| `BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_EUDEV` | devtmpfs + eudev，规则与热插拔支持更完整 |
| `BR2_ROOTFS_DEVICE_CREATION_STATIC` | 静态设备表，由 device table 生成 `/dev` |

选择原则：

- 资源受限、启动要快 → BusyBox init + devtmpfs（或按需加 mdev）。
- 需要 D-Bus、日志、服务依赖管理 → systemd。
- 验证基线 `qemu_x86_64_defconfig` 没有选 mdev，`/dev` 是 devtmpfs only；要 mdev 得自己开。

关于 systemd：

- 它要求 glibc、MMU、SSP，并会 `select BR2_ROOTFS_MERGED_USR`（`/bin`、`/sbin`、`/lib` 变成指向 `/usr` 的符号链接）。
- udev 由 systemd 自己提供，所以 `/dev management` 的选项直接隐藏，不存在“systemd + eudev”这种组合。
- 2025.02 新增只读根下的 `/var` 处理选项：`BR2_INIT_SYSTEMD_VAR_FACTORY`（tmpfs + factory，默认）、`BR2_INIT_SYSTEMD_VAR_OVERLAYFS`（tmpfs 作 upper 的 overlayfs）、`BR2_INIT_SYSTEMD_VAR_NONE`（自己处理），以及 `BR2_INIT_SYSTEMD_POPULATE_TMPFILES`。
- 内核需要 cgroup、autofs 等选项；Buildroot 会给出依赖提示，按提示补内核片段即可（基线 `board/qemu/x86_64/linux.config` 已含 `CONFIG_CGROUPS=y`、`CONFIG_AUTOFS4_FS=y`）。

## 2. 主机名、密码与串口登录

```text
System configuration
├── Enable root login with password      # BR2_TARGET_ENABLE_ROOT_LOGIN，默认 y
├── System hostname                  -> oslab
├── System banner                    -> Welcome to oslab
├── Root password                    -> 设置密码
└── Run a getty (login prompt) after boot
    └── getty port                   -> ttyS0
```

对应：

```text
BR2_TARGET_GENERIC_HOSTNAME="oslab"
BR2_TARGET_ENABLE_ROOT_LOGIN=y
BR2_TARGET_GENERIC_ROOT_PASSWD="你的密码"
BR2_TARGET_GENERIC_GETTY_PORT="ttyS0"
```

注意：

- `Root password` 只在 `BR2_TARGET_ENABLE_ROOT_LOGIN=y` 时出现；关掉登录后 `/etc/shadow` 里的 root 密码字段写成 `*`，root 不能用密码登录。
- 填明文时，Buildroot 在构建期按 `BR2_TARGET_GENERIC_PASSWD_METHOD`（默认 `sha-256`，可选 `sha-512`）编码后写入 `/etc/shadow`。明文会原样出现在 `.config`、defconfig 甚至构建日志里，生产环境不要提交真实密码。
- 也可以直接填已哈希的值：以 `$1$`（md5）、`$5$`（sha256）、`$6$`（sha512）开头会被当作已编码，但每个 `$` 必须写成 `$$`，例如 `$$6$$salt$$hash`，否则会被 make 当作变量展开。
- `BR2_TARGET_GENERIC_GETTY_PORT` 默认是 `console`（跟随内核控制台）；显式写 `ttyS0` 时必须与内核命令行里的 `console=` 一致，否则看不到登录提示。
- getty 还有 `BR2_TARGET_GENERIC_GETTY_BAUDRATE`（默认保持内核，值 `0`）与 `BR2_TARGET_GENERIC_GETTY_TERM`（默认 `vt100`）；后两项在 systemd 下不生效。

## 3. 用 overlay 注入文件

overlay 是一个目录，其内容会**覆盖合并**到 `output/target/`：

```text
BR2_ROOTFS_OVERLAY="$BR2_EXTERNAL/board/qemu-x86_64/rootfs-overlay"
```

多个 overlay 用空格分隔，后面的覆盖前面的。

典型结构：

```text
rootfs-overlay/
├── etc/
│   ├── hostname
│   └── init.d/S99oslab
└── usr/
    └── local/bin/oslab-init
```

规则：

- 同名文件覆盖，不会删除目标树中原有文件。
- 权限位与符号链接会保留；脚本要提前 `chmod +x`。
- 复制时会跳过 `.git`、`.svn`、`.hg` 等版本控制目录、名为 `.empty` 的文件以及以 `~` 结尾的文件。
- overlay 在打包根文件系统之前、post-build 脚本之前应用。
- 启用 merged `/usr`（systemd 会自动启用 `BR2_ROOTFS_MERGED_USR`）时，overlay 里不要放 `/bin`、`/lib`、`/sbin`：它们是指向 `/usr` 的符号链接，放进去不会按预期生效；程序与库应放到 `/usr/bin`、`/usr/sbin`、`/usr/lib`。

验证：

```bash
ls -l output/target/etc/init.d/S99oslab
```

## 4. 自建一个本地包

以 `hello` 为例，源码放在外部树内，避免依赖外网。

### 目录

```text
$BR2_EXTERNAL/package/hello/
├── Config.in
├── hello.mk
└── src/
    ├── Makefile
    ├── hello.c
    └── LICENSE
```

`hello.c`：

```c
#include <stdio.h>

int main(void)
{
    printf("hello from oslab\n");
    return 0;
}
```

`src/Makefile`：

```make
CC ?= cc
CFLAGS ?= -O2 -Wall

hello: hello.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f hello

.PHONY: clean
```

`Config.in`：

```text
config BR2_PACKAGE_HELLO
	bool "hello"
	help
	  OS Lab 示例包。
```

`hello.mk`：

```make
HELLO_VERSION = 1.0
HELLO_SITE = $(BR2_EXTERNAL_OSLAB_PATH)/package/hello/src
HELLO_SITE_METHOD = local
HELLO_LICENSE = MIT
HELLO_LICENSE_FILES = LICENSE

define HELLO_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) -C $(@D)
endef

define HELLO_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/hello $(TARGET_DIR)/usr/bin/hello
endef

$(eval $(generic-package))
```

要点：

- `SITE_METHOD = local` 表示直接从本地目录取源码，不打包、不下载。
- `TARGET_CONFIGURE_OPTS` 会传入交叉编译器、sysroot、目标架构参数。
- `$(@D)` 是该包的构建目录（`output/build/hello-1.0/`）。
- 本地包修改源码后需要 `make hello-rebuild` 才会重新安装。

在 `$BR2_EXTERNAL/Config.in` 中引入：

```text
source "$BR2_EXTERNAL_OSLAB_PATH/package/hello/Config.in"
```

### 编译与验证

```bash
cd "$BR2"
make hello            # 只构建这个包
make                  # 完整构建并打包根文件系统
file output/target/usr/bin/hello
```

启动后在目标系统中执行 `hello`，应输出 `hello from oslab`。

### 包的生命周期命令

| 命令 | 作用 |
| --- | --- |
| `make hello` | 构建并安装该包 |
| `make hello-rebuild` | 重新构建并覆盖安装 |
| `make hello-dirclean` | 删除该包的构建目录 |
| `make hello-reinstall` | 只重新执行安装步骤 |

## 5. 用户与权限

两种常用方式：

1. **包级用户表**：在包的 `.mk` 中声明 `HELLO_USERS`，Buildroot 在安装时创建用户。
2. **全局用户表**：`System configuration -> Path to the users tables`（`BR2_ROOTFS_USERS_TABLES`，空格分隔的列表）。文件每行形如 `username uid group gid password home shell` 等字段，语法见手册的 users table 章节。

需要更复杂的逻辑时，用 post-build 脚本：

```sh
#!/bin/sh
# board/qemu-x86_64/post-build.sh
set -eu
TARGET_DIR="$1"

# 创建目录并修正权限
install -d -m 0755 "$TARGET_DIR/var/lib/oslab"
```

在配置中挂接：

```text
BR2_ROOTFS_POST_BUILD_SCRIPT="$BR2_EXTERNAL/board/qemu-x86_64/post-build.sh"
BR2_ROOTFS_POST_SCRIPT_ARGS="$BR2_EXTERNAL/board/qemu-x86_64"   # 可选，传给所有 post-* 脚本
```

post-build 脚本可用的环境变量包括 `TARGET_DIR`、`BINARIES_DIR`、`HOST_DIR`、`STAGING_DIR`、`BUILD_DIR`、`BASE_DIR`、`BR2_CONFIG`、`CONFIG_DIR`、`PARALLEL_JOBS`；目标目录同时作为第一个参数传入。

除了 post-build，2025.02 还可以挂接：

| 配置 | 执行时机 |
| --- | --- |
| `BR2_ROOTFS_PRE_BUILD_SCRIPT` | 构建开始前 |
| `BR2_ROOTFS_POST_BUILD_SCRIPT` | 所有包装完、打包镜像前 |
| `BR2_ROOTFS_POST_FAKEROOT_SCRIPT` | fakeroot 环境内、镜像生成前 |
| `BR2_ROOTFS_POST_IMAGE_SCRIPT` | 镜像生成后（`start-qemu.sh` 就是这样生成的） |

需要给单个阶段单独传参时，用对应的 `BR2_ROOTFS_POST_BUILD_SCRIPT_ARGS`、`BR2_ROOTFS_POST_FAKEROOT_SCRIPT_ARGS`、`BR2_ROOTFS_POST_IMAGE_SCRIPT_ARGS`，它们会追加在通用的 `BR2_ROOTFS_POST_SCRIPT_ARGS` 之后。

## 6. 只读根（节点 OS 的基线）

目标：根文件系统以只读挂载，运行时数据写入 tmpfs。这是不可变节点 OS 的起点；A/B 分区、squashfs 只读镜像与升级代理属于后续镜像与更新层，见 [05-boot-image.md](05-boot-image.md)。

```text
System configuration
└── [ ] Remount root filesystem read-write during boot
        BR2_TARGET_GENERIC_REMOUNT_ROOTFS_RW=n
```

这一项默认是 `y`（内核先以只读挂载根，再由 init 脚本 remount 成读写）；关掉它才会保持只读。如果 init 选了 systemd，还要在 `System configuration` 里选择只读根的 `/var` 处理方式（`BR2_INIT_SYSTEMD_VAR_FACTORY` / `_VAR_OVERLAYFS` / `_VAR_NONE`），否则 systemd 可能因 `/var` 不可写而起不来。

再通过 overlay 提供 `/etc/fstab`：

```text
# /etc/fstab
/dev/root   /        ext4    ro,noatime          0 1
tmpfs       /tmp     tmpfs   mode=1777,nosuid,nodev 0 0
tmpfs       /var     tmpfs   mode=0755,nosuid,nodev 0 0
tmpfs       /run     tmpfs   mode=0755,nosuid,nodev 0 0
```

注意：

- `/var` 全量 tmpfs 会丢失日志与状态，需要持久化的子目录要单独挂载或改为读写分区。
- 只读根下，SSH host key、machine-id 等首次启动生成的文件需要放到可写位置或预生成。
- 更彻底的做法是 squashfs 只读镜像 + 上层 overlayfs，本章不展开，可按同一思路在 init 脚本中挂载。

验证：

```bash
mount | grep ' / '
touch /test 2>&1        # 应报 Read-only file system
touch /tmp/test         # 应成功
```

## 7. 验证清单

- [ ] `cat /etc/hostname` 与配置一致
- [ ] 登录需要密码（或按预期免密）
- [ ] `grep ^root /etc/shadow` 显示编码后的哈希（关闭密码登录时应为 `*`）
- [ ] overlay 中的文件出现在 `output/target/` 且权限正确
- [ ] `hello` 能编译、安装、在目标系统运行
- [ ] `ls /dev` 与所选 `/dev` 管理方式一致（devtmpfs only 时没有 mdev 生成的节点规则）
- [ ] `mount` 显示根为 `ro`（启用只读根时），`/tmp` 为 tmpfs
- [ ] post-build 脚本中的 `echo` 出现在构建日志中

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| overlay 文件没生效 | 路径错误或构建被缓存 | 检查路径；`make clean` 后重建 |
| overlay 里的 `/bin`、`/sbin` 内容消失 | 启用了 merged `/usr`（systemd 默认） | 改放到 `/usr/bin`、`/usr/sbin`、`/usr/lib` |
| 自建包报 `no configure` | 包类型选错（用了 autotools 宏） | 纯 Makefile 项目用 `generic-package` |
| 本地包改了代码没变化 | 源码在 `build/` 中有旧副本 | `make hello-rebuild` 或 `make hello-dirclean hello` |
| 脚本无执行权限 | overlay 中权限位丢失 | 在源目录 `chmod +x` 后重新构建 |
| 填了哈希密码仍登录失败 | `$` 没有双写，被 make 展开 | 写成 `$$6$$salt$$hash` 形式 |
| systemd 下找不到 `/dev` 管理选项 | systemd 自带 udev，选项被隐藏 | 正常，不需要额外选 eudev |
| systemd 起不来 | 内核缺 cgroup/autofs 等选项 | 按 Buildroot 依赖提示补内核片段 |
| 只读根下 systemd 服务启动失败 | 没有选 `/var` 处理方式，或服务需要写 `/var` | 选 `BR2_INIT_SYSTEMD_VAR_*`，或单独挂载可写分区 |

## 版本升级影响

- init 与 `/dev` 管理选项名称稳定，但 systemd 的依赖条件会随版本变化（2025.02 起新增只读根下的 `/var` 处理选项）。
- 包的构建宏（`generic-package`、`autotools-package`、`cmake-package`）接口稳定；升级时注意 `$(TARGET_CONFIGURE_OPTS)` 等变量是否有新增项。
- 只读根的默认行为由 `BR2_TARGET_GENERIC_REMOUNT_ROOTFS_RW` 控制（默认 `y`），升级后确认默认值。
- 根密码的编码方式由 `BR2_TARGET_GENERIC_PASSWD_METHOD` 决定（默认 `sha-256`），旧配置里如果有预生成的 `$1$` 哈希，升级后仍可用，但建议换成 sha-512。
