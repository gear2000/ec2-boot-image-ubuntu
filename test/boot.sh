#!/bin/sh
# Puts the image files in /os on an ext4 disk and boots it in QEMU, the way ec2-install-boot
# does it on an EC2 instance. Then checks the serial log.
set -eu
cmdline='root=LABEL=TARGET_ROOT ro console=ttyS0 selinux=0'
log=/serial.log

# cp fails unless exactly one kernel and one initrd match.
cp /os/boot/vmlinuz* /vmlinuz
cp /os/boot/initr* /initrd
echo 'LABEL=TARGET_ROOT / ext4 defaults 0 1' > /os/etc/fstab
# ponytail: the disk also gets probe.service, which the installer does not add. Nobody can log in to look.
cp /test/probe.service /os/etc/systemd/system/
ln -s ../probe.service /os/etc/systemd/system/multi-user.target.wants/
truncate -s 2G /disk.raw
mkfs.ext4 -q -L TARGET_ROOT -d /os /disk.raw

qemu-system-x86_64 -enable-kvm -cpu host -m 2048 -display none -no-reboot -serial "file:$log" \
  -kernel /vmlinuz -initrd /initrd -append "$cmdline" \
  -drive file=/disk.raw,if=none,id=d0,format=raw -device nvme,drive=d0,serial=disk0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 &
qemu=$!

for _ in $(seq 180); do
  sleep 1
  grep -qs -e 'PROBE end' -e 'Kernel panic' -e 'emergency mode' "$log" && break
  kill -0 "$qemu" || break
done
kill "$qemu" || true

fail=0
check() {  # check <name> <pattern>
  if grep -Eq -- "$2" "$log"; then echo "PASS: $1"; else echo "FAIL: $1"; fail=1; fi
}
if grep -q 'Kernel panic' "$log"; then echo "FAIL: kernel panic"; fail=1; fi
check "kernel command line" "Command line: $cmdline"
check "multi-user.target" 'Reached target .*Multi-User System'
check "DHCP address" 'DHCPv4 address [0-9.]+'
check "DNS" 'PROBE dns ok'
check "ENA driver loads" 'PROBE ena ok'
check "root is writable" 'PROBE root is writable'
check "/etc/hosts and /etc/machine-id" 'PROBE hosts and machine-id ok'
check "ssm-user becomes root with sudo" 'PROBE ssm-user becomes root with sudo'
check "time sync enabled, running and pointed at 169.254.169.123" 'PROBE timesyncd uses 169.254.169.123'
check "SSM agent started" 'Started .*amazon-ssm-agent'
# Without EC2 credentials the agent then stops, and systemd starts it again later.
check "SSM agent looked for its EC2 identity" 'Checking if agent identity type EC2'
check "no failed units" 'PROBE failed units: 0'
if [ "$fail" = 1 ]; then cat "$log"; fi
exit "$fail"
