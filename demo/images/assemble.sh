#!/bin/sh
set -eu

mkdir -p /stage /out
tar -xzf /inputs/rootfs.tar.gz -C /stage
mkdir -p /stage/boot
cp /inputs/bzImage /stage/boot/bzImage
cp /inputs/initrd.cpio.gz /stage/boot/initrd.cpio.gz
truncate -s 128M /out/disk.img
mke2fs -q -t ext4 -F -U 11111111-2222-3333-4444-555555555555 -d /stage /out/disk.img
cd /inputs
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -czf /out/bundle.tar.gz \
    bzImage kernel.manifest \
    initrd.cpio.gz initrd.manifest \
    rootfs.tar.gz rootfs.manifest
cd /out
{
    echo "name=images"
    echo "version=0.0.1-demo"
    echo "buildroot=${BUILDROOT_VERSION}"
    echo "disk=disk.img size=$(stat -c%s disk.img) sha256=$(sha256sum disk.img | cut -d' ' -f1)"
    echo "bundle=bundle.tar.gz size=$(stat -c%s bundle.tar.gz) sha256=$(sha256sum bundle.tar.gz | cut -d' ' -f1)"
} > images.manifest
