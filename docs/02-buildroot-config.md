# 02 配置体系与外部树

## 目标

掌握 Buildroot 的三层配置：内置 `defconfig`、构建目录的 `.config`、以及 `BR2_EXTERNAL` 外部树。完成后你能把自定义配置、自建包、板级文件独立于 Buildroot 源码保存，升级 Buildroot 时只替换源码目录。

## 前置条件

- 已完成 [01-buildroot-basics.md](01-buildroot-basics.md)，能构建并启动最小系统。

## 1. 三层配置关系

```text
configs/qemu_x86_64_defconfig     内置基线（只读，不要改）
            │ make qemu_x86_64_defconfig
            ▼
       .config                    当前生效配置（可直接改，但易丢）
            │ make savedefconfig
            ▼
  $BR2_EXTERNAL/configs/my_defconfig   自己的基线（纳入版本控制）
```

`defconfig` 是「最小差异集」：`savedefconfig` 只保留与默认值不同的条目，所以它比 `.config` 短得多，适合做代码评审。**不要把 `.config` 提交进仓库**，它包含大量默认值且随版本漂移。

## 2. 使用 menuconfig

```bash
cd "$BR2"
make menuconfig
```

常用按键：

| 按键 | 作用 |
| --- | --- |
| `↑` `↓` | 移动 |
| `Enter` | 进入子菜单 |
| `空格` | 切换 `[ ]` / `[*]` / `< >`（模块） |
| `/` | 搜索配置项（可按名称或说明文字） |
| `?` | 查看当前项的帮助与依赖 |
| `Esc` `Esc` | 返回 / 退出 |

顶层菜单与用途：

| 菜单 | 关注点 |
| --- | --- |
| Target options | 架构、CPU、ABI、浮点 |
| Toolchain | 内部/外部工具链、C 库、gcc 版本、ccache |
| System configuration | hostname、root 密码、getty、init 系统、/dev 管理 |
| Kernel | 内核版本、defconfig、配置片段、设备树 |
| Target packages | 所有可选软件包 |
| Filesystem images | 产出 ext2/ext4/squashfs/initramfs 等 |
| Bootloaders | U-Boot、GRUB 等 |
| Host utilities | 宿主机工具 |

搜索是最常用的功能。例如找 ssh 服务端：

```text
/  ->  输入 dropbear  ->  回车
```

结果会显示配置项名称、所在路径和依赖条件。

## 3. 修改并保存为自定义 defconfig

先改几个能立即观察到的项：

1. `System configuration -> System hostname` 改为 `oslab`。
2. `System configuration -> Root password` 设为你的密码（会以哈希形式写入目标系统的 `/etc/shadow`）。
3. 可选：`Target options -> Enable compiler cache`。

退出时选择保存。然后导出最小配置：

```bash
make savedefconfig
```

会在 Buildroot 源码根目录生成 `defconfig`。把它放进外部树：

```bash
mkdir -p "$BR2_EXTERNAL/configs"
cp defconfig "$BR2_EXTERNAL/configs/my_qemu_defconfig"
```

以后从零开始：

```bash
cd "$BR2"
make BR2_EXTERNAL="$BR2_EXTERNAL" my_qemu_defconfig
make -j"$(nproc)"
```

## 4. 使用输出目录分离（O=）

把源码与产物分开，便于同时构建多套配置：

```bash
make O="$WORK/out-qemu-x86_64" qemu_x86_64_defconfig
make O="$WORK/out-qemu-x86_64" -j"$(nproc)"
```

产物位于 `$WORK/out-qemu-x86_64/images/`。注意：使用 `O=` 时，`.config`、`output/` 都在该目录内，源码树保持干净。

清理同样带上 `O=`：

```bash
make O="$WORK/out-qemu-x86_64" clean
```

## 5. 创建 BR2_EXTERNAL 外部树

外部树用于存放所有「不属于 Buildroot 上游」的东西：自定义包、板级配置、内核片段、overlay、post-build 脚本。

### 目录结构

```text
$BR2_EXTERNAL/
├── external.desc              # 必需：外部树名称
├── external.mk                # 必需：引入所有包的 .mk
├── Config.in                  # 必需：引入所有包的 Config.in
├── configs/
│   └── my_qemu_defconfig      # 自定义 defconfig
├── board/
│   └── qemu-x86_64/
│       ├── kernel.fragment    # 内核配置片段（第 03 章）
│       ├── rootfs-overlay/    # 根文件系统 overlay（第 04 章）
│       └── post-build.sh
└── package/
    └── hello/
        ├── Config.in
        └── hello.mk
```

### 三个必需文件

`external.desc`：

```text
name: OSLAB
desc: OS Lab customizations
```

`name` 会成为变量前缀，例如 `BR2_EXTERNAL_OSLAB_PATH`。名称只能包含大写字母、数字和下划线。

`external.mk`：

```make
include $(sort $(wildcard $(BR2_EXTERNAL_OSLAB_PATH)/package/*/*.mk))
```

`Config.in`：

```text
source "$BR2_EXTERNAL_OSLAB_PATH/package/hello/Config.in"
```

Buildroot 会自动 source 外部树的 `Config.in`，并自动把外部树的 `configs/` 加入可选 defconfig 列表。

### 挂载外部树

两种等价方式：

```bash
# 方式一：环境变量，建议写进 ~/.bashrc
export BR2_EXTERNAL="$WORK/br2-external"

# 方式二：每次命令行传入
make BR2_EXTERNAL="$WORK/br2-external" menuconfig
```

多个外部树用冒号分隔，顺序有意义（后者覆盖前者同名项）：

```bash
export BR2_EXTERNAL="$WORK/br2-external:$WORK/br2-vendor"
```

验证是否生效：

```bash
cd "$BR2"
make BR2_EXTERNAL="$WORK/br2-external" menuconfig
```

进入 `Target packages`，应能在列表底部看到 `External options`，里面有你定义的包。

## 6. 固定版本与校验

Buildroot 默认会为每个包选择一个版本。要固定版本，在外部树里用 `Config.in` 的字符串选项覆盖：

```text
config BR2_PACKAGE_HELLO_VERSION
	string
	default "1.0"
```

或者在包 `.mk` 里直接写死 `HELLO_VERSION = 1.0`。第三方下载建议同时提供 `HELLO_SITE`、`HELLO_SOURCE`（文件名）与哈希文件，具体写法见 [04-rootfs.md](04-rootfs.md) 的自建包示例。

## 7. 验证清单

- [ ] `make savedefconfig` 生成的 `defconfig` 中能看到你修改的 hostname / 密码项（密码以 `BR2_TARGET_GENERIC_ROOT_PASSWD` 形式出现）
- [ ] `$BR2_EXTERNAL` 下 `external.desc`、`external.mk`、`Config.in` 齐全
- [ ] `make BR2_EXTERNAL=... my_qemu_defconfig` 能成功载入
- [ ] `menuconfig` 中能看到 `External options`
- [ ] `O=` 构建目录下生成独立 `.config` 与 `images/`

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `BR2_EXTERNAL ... does not exist` | 路径写错或未导出 | `echo $BR2_EXTERNAL`，使用绝对路径 |
| 外部包不出现 | `Config.in` 未 source 或 `external.mk` 未 include | 对照本章模板检查 |
| 改了 defconfig 不生效 | 仍在旧构建目录 | 重新 `make <defconfig>` 或 `make olddefconfig` 后确认 |
| `savedefconfig` 输出为空 | 用的是默认配置且未改动 | 正常，说明没有与默认值的差异 |
| 切换配置后编译报错 | 旧产物残留 | `make clean` 后重来，或使用独立的 `O=` 目录 |

## 版本升级影响

- 外部树格式在 Buildroot 各版本间稳定，`external.desc` / `external.mk` / `Config.in` 基本无需改动。
- 升级后必须重跑 `make <defconfig>` 并检查 `menuconfig` 中是否有被重命名或移除的 `BR2_*` 选项；`make olddefconfig` 会把已失效的选项丢弃。
- `configs/` 中引用了 `BR2_LINUX_KERNEL_*`、`BR2_TARGET_UBOOT_*` 等版本相关项时，逐项对照新版本 `configs/` 下的官方 defconfig。
