# ec2-boot-image-ubuntu

Ubuntu 26.04 as a bootable OCI image, `config0/ec2-boot-image-ubuntu` on Docker Hub, public.
Ordinary Docker base images have no kernel, no initrd and no init. This one has:

- the AWS kernel and one initrd in `/boot`, not tied to one host
- systemd, DHCP on ethernet with systemd-networkd, DNS with systemd-resolved
- the AWS SSM agent, started at boot
- systemd-timesyncd, which takes the time from the Amazon Time Sync Service at `169.254.169.123`

There is no SSH server, no cloud-init and no password. Access is through SSM.

## The stage 1 image

`config0/ec2-boot-image-ubuntu:latest-stage1` (and `<commit>-stage1`) is a small memory OS built from
this image by the recipe in [ec2-install-boot](https://github.com/gear2000/ec2-install-boot): the same
kernel, systemd, networkd, resolved, timesyncd and the small part of the ec2-install-boot CLI. It has no
SSM agent, no sudo and no install code. It is an image `FROM scratch` with three files: `stage1-vmlinuz`,
`stage1-initrd.img` and `stage1.sha256`.

## How ec2-install-boot uses it

ec2-install-boot boots every machine from disk 0. Its stage 0 writes the stage 1 files of `latest-stage1`
to disk 0, and unpacks this image (stage 2) onto an ext4 disk labelled `TARGET_ROOT` with an `/etc/fstab`.
At each boot, stage 1 runs from RAM, reads S3, and switches root to this OS on disk 1, which then runs on
the kernel of stage 1. That is why stage 1 and stage 2 come from the same image. With `TRANSITION=kexec`,
stage 1 loads the kernel and initrd of `/boot` on disk 1 instead, with:

```
root=LABEL=TARGET_ROOT ro console=ttyS0 selinux=0
```

Add a layer on top of the image for more behaviour. Stage 1 must have the kernel of stage 2: use the
`<commit>-stage1` tag of the same commit as the base of your stage 2 (`latest` moves), or `TRANSITION=kexec`.

## Build and test

```
task build   # builds the image and its stage 1 image
task test    # puts the image on an ext4 disk and boots that in QEMU, and boots the stage 1 files. Needs /dev/kvm
```

## Not proven

- The stage 1 image is built from the recipe of ec2-install-boot at the commit named in the Taskfile.
- The QEMU test of stage 1 boots its files and checks DHCP, the time server and the missing SSM agent and
  sudo. The switch root from stage 1 into this image is tested in ec2-install-boot.
- It ran on one real EC2 instance only: on 2026-12-25 ec2-install-boot installed it on a `t3.small`, and SSM Run Command reached it over ENA. No other instance type was tried.
- An interactive Session Manager shell was not tried.
- QEMU has no ENA network card and no EC2 credentials. The QEMU test gets its DHCP address through virtio, and shows that the SSM agent starts, not that it registers.
- QEMU cannot reach `169.254.169.123`. The QEMU test shows that systemd-timesyncd is enabled, runs and has that server. That it syncs the clock was seen on the one EC2 instance of 2026-12-25 only.

License: Apache License 2.0, see [LICENSE](LICENSE).
