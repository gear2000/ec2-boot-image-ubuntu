#!/bin/sh
# The stage 1 image must carry the same vmlinuz as stage 2 /boot/vmlinuz-*.
set -eu
version=$(ls /os/lib/modules)
vmlinuz=$(ls /os/boot/vmlinuz-*)
stage2=$(sha256sum "$vmlinuz" | awk '{print $1}')
stage1=$(awk '$2 == "stage1-vmlinuz" {print $1}' /stage1/stage1.sha256)
if [ "$stage2" = "$stage1" ]; then
  echo "PASS: stage 1 and stage 2 share kernel $version"
else
  echo "FAIL: kernel mismatch: stage 2 vmlinuz is $stage2, stage1.sha256 has $stage1" >&2
  exit 1
fi
