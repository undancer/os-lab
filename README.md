# os-lab

延续 k3os 思路的 **x86_64 不可变节点 OS** 构建实验与文档：根文件系统只读、系统以整镜像交付，Buildroot 只是构建系统。

以 Buildroot 为主线，从最小可启动系统出发，逐步覆盖配置体系、内核裁剪、根文件系统定制、节点磁盘镜像与跨架构移植参考，并对比其他构建路线。

- 文档入口：[docs/README.md](docs/README.md)
- 基线版本：Buildroot `2025.02.20`（2025.02.x LTS）
- 目标平台：x86_64 服务器节点（UEFI 启动、只读根，A/B 更新与升级代理为后续目标）
- 验证基线：QEMU x86_64（`qemu_x86_64_defconfig`）只用于验证工具链与产物契约，不是节点最终配置
- 跨架构：aarch64 与 RISC-V 仅作移植参考，不是交付目标

## 目录

```text
docs/
├── README.md                  系列导读与约定
├── 00-environment.md          宿主机准备
├── 01-buildroot-basics.md     最小系统
├── 02-buildroot-config.md     配置体系与外部树
├── 03-kernel.md               内核定制
├── 04-rootfs.md               根文件系统定制
├── 05-boot-image.md           启动链与磁盘镜像
├── 06-cross-arch.md           跨架构验证与移植参考
├── 07-alternatives.md         其他路线与选型
├── 08-reproducible-ci.md      可复现构建与 CI
├── 09-troubleshooting.md      故障排查
└── appendix/glossary.md       术语表
```
