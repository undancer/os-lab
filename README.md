# os-lab

自定义 Linux 系统的构建实验与文档。

以 Buildroot 为主线，从最小可启动系统出发，逐步覆盖配置体系、内核裁剪、根文件系统定制、磁盘镜像与跨架构，并对比其他构建路线。

- 文档入口：[docs/README.md](docs/README.md)
- 基线版本：Buildroot `2025.02.20`（2025.02.x LTS）
- 默认目标：QEMU x86_64；跨架构覆盖 aarch64 与 RISC-V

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
├── 06-cross-arch.md           跨架构与板级适配
├── 07-alternatives.md         其他路线与选型
├── 08-reproducible-ci.md      可复现构建与 CI
├── 09-troubleshooting.md      故障排查
└── appendix/glossary.md       术语表
```
