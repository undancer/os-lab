# 09 故障排查

## 目标

按「现象 → 定位 → 修复」索引常见问题。每条都给出可以直接执行的诊断命令，避免凭印象改配置。

## 通用诊断手段

| 手段 | 命令 | 用途 |
| --- | --- | --- |
| 显示完整命令 | `make V=1` | 看 Buildroot 实际执行了什么 |
| 查看某包构建目录 | `ls output/build/<pkg>-<ver>/` | 找 `config.log`、编译日志、源码残留 |
| 只重建某个包 | `make <pkg>-rebuild` | 跳过无关部分快速验证 |
| 清掉某个包 | `make <pkg>-dirclean` | 包状态异常时彻底重来 |
| 依赖关系图 | `make graph-depends` | 确认包是否被错误依赖 |
| 体积分析 | `make graph-size` | 找出占空间最大的包 |
| 配置项查询 | `menuconfig` 内按 `/` | 找 `BR2_*` 的名称与依赖 |
| 包信息 | `make show-info` | JSON 形式的包/目标信息 |
| 许可证信息 | `make legal-info` | 产物在 `output/legal-info/` |

## 1. 环境与下载

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| 报错提到 `case-sensitive` / `case-insensitive` | `df -T <工作目录>` 不是 ext4/xfs | 把工作目录移到 Linux 大小写敏感分区；WSL 下用 `~/` 而非 `/mnt/*` |
| `bison: not found`、`flex: not found`、`bc: not found` | 宿主依赖缺失 | 按 [00-environment.md](00-environment.md) 安装 |
| `make menuconfig` 报 ncurses 错误 | 缺 `libncurses-dev` / `ncurses-devel` | 安装开发包后重开 |
| 下载 403/超时 | 网络或镜像问题 | 设置 `http_proxy`/`https_proxy`；或配置 `BR2_PRIMARY_SITE` 镜像；重试前删除对应 `.stamp_downloaded` |
| 下载包校验失败 | 上游文件变化或缓存损坏 | 删除 `$BR2_DL_DIR` 中对应文件后重下 |
| 磁盘写满 | `du -sh output/*`、`du -sh $BR2_DL_DIR` | `make clean` 清构建目录；下载缓存移到其他盘 |
| `No rule to make target '<name>_defconfig'` | 配置名拼错或版本无此配置 | `ls configs | grep <关键词>` 对照实际文件名 |

下载缓存重试：

```bash
rm -f output/build/<pkg>-<ver>/.stamp_downloaded
make <pkg>
```

## 2. 编译失败

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| 某包编译报错 | 看 `output/build/<pkg>-<ver>/` 下的日志与 `config.log` | 先判断是包自身问题还是配置问题；用 `make V=1 <pkg>` 复现 |
| 改了源码但构建无变化 | 本地包源码被复制到 `build/` 后未同步 | `make <pkg>-rebuild`；必要时 `make <pkg>-dirclean` 后重建 |
| 自建包报 `no configure script` | 用错包基础设施 | 纯 Makefile 用 `generic-package`；autotools 用 `autotools-package` |
| 找不到头文件/库 | 包未正确使用交叉编译变量 | 检查 `.mk` 中是否使用 `$(TARGET_CONFIGURE_OPTS)`、`$(TARGET_MAKE_ENV)` |
| 主机工具版本冲突 | 包同时需要 host 与 target 版本 | 在 `Config.in` 加 `select BR2_PACKAGE_HOST_<X>` 或声明 `DEPENDENCIES` |
| 切换配置后大面积报错 | 旧产物与配置不匹配 | `make clean` 后重建，或使用独立 `O=` 目录 |
| `internal error: Kconfig` 类报错 | 配置项依赖不满足 | `make olddefconfig` 看被丢弃的项，回到 `menuconfig` 按依赖补选 |

## 3. 内核与启动

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| 内核配置改了不生效 | 只改了 `output/build/linux-*/.config` | `make linux-rebuild` |
| 内核片段未合并 | `grep CONFIG_X output/build/linux-*/.config` | 检查 `BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES` 路径；文件不能是 CRLF |
| 启动停在 `Waiting for root device` | `cat /proc/cmdline` 看不到（未启动）；查 QEMU/bootloader 参数 | 修正 `root=`；把存储驱动与文件系统驱动设为 `=y` 而非 `=m` |
| 内核 panic 找不到 init | 根文件系统为空或 init 路径错 | 挂载镜像检查 `/sbin/init`；确认 `BR2_INIT_*` 与实际一致 |
| 节点完全没有控制台输出 | 串口重定向、`console=` 或 IPMI 配置 | 确认节点串口/IPMI 可用；`console=` 与内核命令行一致 |
| 有启动器输出但内核不启动 | ESP 中的内核路径或启动项不对 | 检查启动器配置与 `EFI/BOOT` 路径 |
| （跨架构移植）有 U-Boot 输出但内核不启动 | 文件未放到 boot 分区或名字不对 | U-Boot 下 `fatls mmc 0:1` 确认文件；检查 `bootcmd`/`bootargs` |
| （跨架构移植）DTB 与板卡不匹配 | 加载了错误 DTB | 换正确 DTS；确认 `BR2_LINUX_KERNEL_INTREE_DTS_NAME` |

查看实际生效的内核配置（需启用 `CONFIG_IKCONFIG_PROC`）：

```bash
zcat /proc/config.gz | grep CONFIG_EXT4_FS
```

## 4. QEMU

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| `Could not access KVM kernel module` | `/dev/kvm` 不可用 | 用 TCG 运行；或 `sudo usermod -aG kvm $USER` 后重新登录；虚拟机需开启嵌套虚拟化 |
| 启动后立刻退出 | 缺少 `-nographic` 或串口未重定向 | 使用生成的 `start-qemu.sh`，不要手写漏参数 |
| 无登录提示 | getty 端口与 `console=` 不一致 | 两者统一为 `ttyS0`（x86）或 `ttyAMA0`（arm64 virt） |
| 挂载 rootfs 失败 | `if=virtio` 对应 `/dev/vda`，写成了 `/dev/sda` | 按驱动类型修正根设备名 |
| 退出 QEMU | — | `Ctrl-A` 然后 `X`；或系统内 `poweroff` |

## 5. 系统内问题

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| root 登录失败 | `/etc/shadow` 中的密码配置 | 检查 `BR2_TARGET_GENERIC_ROOT_PASSWD`；`make clean` 后重建 |
| 网络不通 | `ip link`、`ip addr`、`udhcpc -i eth0` | 选上 DHCP 客户端；确认网卡驱动与接口名 |
| 域名解析失败 | `cat /etc/resolv.conf` | 通过 overlay 提供 `resolv.conf`，或使用 DHCP 下发 DNS |
| 服务不自动启动 | BusyBox init 看 `/etc/init.d/S*` 权限；systemd 看 `systemctl status` | 脚本需可执行；systemd unit 需 `enable`（用 overlay 放 `*.wants/` 链接） |
| 只读根下写文件失败 | `mount | grep ' / '` | 预期行为；把需要写入的目录挂 tmpfs 或独立分区 |
| 时间不正确 | 无 RTC 或未同步 | 安装 NTP 客户端；或从 RTC 读取 |
| 磁盘空间异常 | `df -h`、`du -sh /*` | 检查日志目录是否写满 tmpfs |

## 6. 镜像与写盘

| 现象 | 定位 | 修复 |
| --- | --- | --- |
| `genimage` 报文件缺失 | `ls output/images/` | 修正 `genimage.cfg` 中的 `files` 名称 |
| 写入后无法启动 | `lsblk` 确认写的是整盘 | 对整盘 `dd`，不是分区；写前核对设备 |
| 分区表异常 | `fdisk -l node.img` | 检查 genimage 的 GPT 分区定义与 GUID |
| 节点启动到一半重启 | 供电、内存或内核崩溃 | 换电源/内存；通过串口或 IPMI 看内核日志最后一行 |
| 镜像能挂载但不能启动 | 缺 bootloader 或 ESP 路径不对 | 检查 ESP 内容与 UEFI 启动项 |
| （跨架构移植）写入后板卡无反应 | bootloader 偏移或格式不对 | 查板级文档的烧录偏移与格式 |

## 7. 定位流程建议

遇到问题时按这个顺序收敛，避免一次改多个地方：

1. 确认问题发生在哪一阶段：环境 → 下载 → 编译 → 启动 → 系统内。
2. 用验证基线复现：`qemu_x86_64_defconfig` 是否正常（它不是节点目标配置）。
3. 二分改动：把自定义配置逐项加回，找到第一个导致问题的项。
4. 记录复现命令与完整报错，再查官方手册或邮件列表。
5. 修复后从干净目录重建一次，确认不是缓存掩盖了问题。

## 版本升级影响

- 本章命令在 Buildroot 各版本间基本稳定；`make show-info`、`graph-depends` 等辅助目标若行为变化，以 `make help` 输出为准。
- 升级后出现的新报错，先判断是否由被移除的 `BR2_*` 选项引起：`make olddefconfig` 会丢弃未知项，`menuconfig` 中搜索原名称可确认。
