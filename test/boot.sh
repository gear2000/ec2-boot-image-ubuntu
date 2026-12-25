#!/bin/sh
# Puts the image files in /os on an ext4 disk and boots it in QEMU, the way ec2-install-boot
# does it on an EC2 instance. Then checks the serial log. It boots three times: the image as it is,
# then with two scripts for stage 2, then with a first script that fails.
set -eu
cmdline='root=LABEL=TARGET_ROOT ro console=ttyS0 selinux=0'
scripts=/os/etc/ec2-install-boot/stage2.d
fail=0

# cp fails unless exactly one kernel and one initrd match.
cp /os/boot/vmlinuz* /vmlinuz
cp /os/boot/initr* /initrd
echo 'LABEL=TARGET_ROOT / ext4 defaults 0 1' > /os/etc/fstab
# With a filesystem labelled PERSISTENT on another disk, the installer adds this.
echo 'LABEL=PERSISTENT /data ext4 defaults,nofail 0 2' >> /os/etc/fstab
mkdir -p /os/data
truncate -s 64M /data.raw
mkfs.ext4 -q -L PERSISTENT -O ^orphan_file,^metadata_csum_seed /data.raw
# ponytail: the disk also gets probe.service, which the installer does not add. Nobody can log in to look.
cp /test/probe.service /os/etc/systemd/system/
ln -s ../probe.service /os/etc/systemd/system/multi-user.target.wants/

boot() {  # boot <log>: put /os on a new disk and boot it until the probe is done
  log=$1
  rm -f /disk.raw
  truncate -s 2G /disk.raw
  mkfs.ext4 -q -L TARGET_ROOT -d /os /disk.raw
  qemu-system-x86_64 -enable-kvm -cpu host -m 2048 -display none -no-reboot -serial "file:$log" \
    -kernel /vmlinuz -initrd /initrd -append "$cmdline" \
    -drive file=/disk.raw,if=none,id=d0,format=raw -device nvme,drive=d0,serial=disk0 \
    -drive file=/data.raw,if=none,id=d1,format=raw -device nvme,drive=d1,serial=disk1 \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 &
  qemu=$!
  for _ in $(seq 180); do
    sleep 1
    grep -qs -e 'PROBE end' -e 'Kernel panic' -e 'emergency mode' "$log" && break
    kill -0 "$qemu" || break
  done
  kill "$qemu" || true
  wait "$qemu" || true
  if grep -q 'Kernel panic' "$log"; then echo "FAIL: kernel panic"; fail=1; fi
}
check() {  # check <name> <pattern>
  if grep -Eq -- "$2" "$log"; then echo "PASS: $1"; else echo "FAIL: $1"; fail=1; fi
}
refuse() {  # refuse <name> <pattern>: the log does not have it
  if grep -Eq -- "$2" "$log"; then echo "FAIL: $1"; fail=1; else echo "PASS: $1"; fi
}

boot /serial.log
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
check "no failed units, without a directory of scripts" 'PROBE failed units: 0'

# In byte order 10 comes before 9.
mkdir -p "$scripts"
cat > "$scripts/10-first.sh" << 'END'
#!/bin/sh
echo "SCRIPT first, uid $(id -u)"
awk '$2 == "00000000" {print "SCRIPT first, default route by " $1}' /proc/net/route
mountpoint -q /data && echo "SCRIPT first, /data is mounted"
touch /run/first
END
cat > "$scripts/9-second.sh" << 'END'
#!/bin/sh
[ -e /run/first ] && echo "SCRIPT second, after the first"
END
chmod 755 "$scripts"/*
echo 'echo "SCRIPT without the right to run"' > "$scripts/5-no-x.sh"
# The mount of /data comes 10 seconds late: it waits for the fsck.
slow=/os/etc/systemd/system/systemd-fsck@.service.d
mkdir $slow
printf '[Service]\nExecStartPre=/bin/sleep 10\n' > $slow/slow.conf
boot /scripts.log
rm -r $slow
check "scripts: the first runs as root" 'SCRIPT first, uid 0'
check "scripts: the network is online before the first runs" 'SCRIPT first, default route by [a-z]'
check "scripts: /data is mounted before the first runs" 'SCRIPT first, /data is mounted'
check "scripts: the second runs after the first" 'SCRIPT second, after the first'
refuse "scripts: a file that is not executable does not run" 'SCRIPT without the right to run'
check "scripts: no failed units" 'PROBE failed units: 0'

cat > "$scripts/10-first.sh" << 'END'
#!/bin/sh
echo "SCRIPT first, fails"
exit 3
END
boot /failing.log
check "failing script: the journal has its output" 'SCRIPT first, fails'
check "failing script: the journal has its name and status" 'stage2.d/10-first.sh ended with status 3'
refuse "failing script: the second does not run" 'running .*9-second.sh'
check "failing script: its unit is failed" 'stage2-scripts.service +loaded +failed'
check "failing script: no other unit is failed" 'PROBE failed units: 1'
check "failing script: multi-user.target" 'Reached target .*Multi-User System'
check "failing script: SSM agent started" 'Started .*amazon-ssm-agent'

if [ "$fail" = 1 ]; then cat /serial.log /scripts.log /failing.log; fi
exit "$fail"
