#!/bin/sh
# Boots stage 1 in QEMU the way GRUB on disk 0 does, without disk 0 and without EC2. It must run
# from RAM on the kernel of the boot image, get a DHCP address, start time sync, have no SSM agent, no
# sudo and no unit for scripts, and start ec2-install-boot, which finds no metadata service and tries again.
set -eu
log=/stage1.log
version=$(ls /os/lib/modules)
(cd /stage1 && sha256sum -c stage1.sha256)
ls -l /stage1
files=$(zstd -dc /stage1/stage1-initrd.img | cpio -t --quiet)

# Nothing listens on port 9 of the host, so the metadata service cannot be reached.
qemu-system-x86_64 -enable-kvm -cpu host -m 2048 -display none -no-reboot -serial "file:$log" \
  -kernel /stage1/stage1-vmlinuz -initrd /stage1/stage1-initrd.img \
  -append "console=ttyS0 kho=off selinux=0 systemd.journald.forward_to_console=1 systemd.setenv=AWS_EC2_METADATA_SERVICE_ENDPOINT=http://10.0.2.2:9" \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 &
qemu=$!
for _ in $(seq 180); do
  sleep 1
  grep -qs -e 'trying again in 10 seconds' -e 'Kernel panic' "$log" && break
  kill -0 "$qemu" || break
done
kill "$qemu" || true

fail=0
check() {  # check <name> <pattern>
  if grep -Eq -- "$2" "$log"; then echo "PASS: stage 1: $1"; else echo "FAIL: stage 1: $1"; fail=1; fi
}
if grep -q 'Kernel panic' "$log"; then echo "FAIL: stage 1: kernel panic"; fail=1; fi
check "the kernel of the boot image, $version" "Linux version $version "
check "DHCP address" 'DHCPv4 address [0-9.]+'
check "time sync started" 'Started .*systemd-timesyncd'
check "ec2-install-boot runs, cannot reach the metadata service, and tries again" \
  'ec2-install-boot: cannot reach the metadata service, S3 or the registry: trying again in 10 seconds'
for f in usr/bin/amazon-ssm-agent usr/bin/sudo etc/systemd/system/stage2-scripts.service; do
  if echo "$files" | grep -qx "$f"; then echo "FAIL: stage 1 has /$f"; fail=1; else echo "PASS: stage 1 has no /$f"; fi
done
# On EC2 stage 1 needs the ena module for the network and a CA bundle for TLS to S3. QEMU proves neither.
if echo "$files" | grep -q '/ena\.ko'; then echo "PASS: stage 1 has the ena module"; else echo "FAIL: stage 1 has no ena module"; fail=1; fi
if echo "$files" | grep -qx 'etc/ssl/certs/ca-certificates\.crt'; then echo "PASS: stage 1 has the CA bundle /etc/ssl/certs/ca-certificates.crt"; else echo "FAIL: stage 1 has no CA bundle /etc/ssl/certs/ca-certificates.crt"; fail=1; fi
if [ "$fail" = 1 ]; then cat "$log"; fi
exit "$fail"
