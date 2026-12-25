# Ubuntu 26.04 that ec2-install-boot can put on a disk and boot on an x86 Nitro EC2 instance.

FROM scratch AS ssm
ADD https://s3.amazonaws.com/ec2-downloads-windows/SSMAgent/latest/debian_amd64/amazon-ssm-agent.deb /ssm.deb

FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
LABEL org.opencontainers.image.source=https://github.com/gear2000/ec2-boot-image-ubuntu
RUN --mount=type=bind,from=ssm,target=/ssm \
    apt-get update \
 && apt-get install -y --no-install-recommends \
      linux-image-aws initramfs-tools zstd \
      systemd systemd-sysv systemd-resolved systemd-timesyncd udev ca-certificates sudo \
      /ssm/ssm.deb \
 && rm -rf /var/lib/apt/lists/*
COPY rootfs/ /
# The links in /boot would match the globs of test/boot.sh a second time. The installer's globs skip them.
# An empty machine-id makes each instance generate its own at its first boot.
RUN systemctl enable systemd-networkd systemd-resolved systemd-timesyncd amazon-ssm-agent stage2-scripts \
 && find /boot -type l -delete \
 && : > /etc/machine-id
