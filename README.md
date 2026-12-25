# ec2-boot-image-ubuntu

Ubuntu 26.04 as a bootable OCI image, `config0/ec2-boot-image-ubuntu` on Docker Hub, public.
Ordinary Docker base images have no kernel, no initrd and no init. This one has:

- the AWS kernel and one initrd in `/boot`, not tied to one host
- systemd, DHCP on ethernet with systemd-networkd, DNS with systemd-resolved
- the AWS SSM agent, started at boot
- systemd-timesyncd, which takes the time from the Amazon Time Sync Service at `169.254.169.123`

There is no SSH server, no cloud-init and no password. Access is through SSM.

## How ec2-install-boot uses it

ec2-install-boot runs from RAM on an x86 Nitro EC2 instance. It unpacks this image onto an ext4 disk
labelled `TARGET_ROOT`, adds `/etc/fstab`, copies the kernel and the initrd to a GRUB disk, and boots them with:

```
root=LABEL=TARGET_ROOT ro console=ttyS0 selinux=0
```

Add a layer on top of the image for more behaviour.

## Build and test

```
task build   # builds the image
task test    # puts it on an ext4 disk and boots that in QEMU. Needs /dev/kvm
```

## Not proven

- It ran on one real EC2 instance only: on 2026-12-25 ec2-install-boot installed it on a `t3.small`, and SSM Run Command reached it over ENA. No other instance type was tried.
- An interactive Session Manager shell was not tried.
- QEMU has no ENA network card and no EC2 credentials. The QEMU test gets its DHCP address through virtio, and shows that the SSM agent starts, not that it registers.
- QEMU cannot reach `169.254.169.123`. The QEMU test shows that systemd-timesyncd is enabled, runs and has that server. That it syncs the clock was seen on the one EC2 instance of 2026-12-25 only.

License: Apache License 2.0, see [LICENSE](LICENSE).
