# syntax=docker/dockerfile:1
#
# Netbooted root filesystems of the NVIDIA Jetson Nano (P3450) nodes, see
# README.md. Built from the root of the repository (base/files):
#
#   docker buildx build -f jetson-nano/Dockerfile --platform linux/arm64 ...
#
# Not Debian like the other images: the NVIDIA drivers of the Nano (Jetson
# Linux R32, kernel 4.9) are built for Ubuntu 18.04, their last release.
#
# Targets (images):
# - jetson-nano-base (iot-lab-linux-base-jetson-nano): netbooted node system
#   (overlay init and boot time setup of the base image), Jetson Linux
#   kernel, initrd, firmware and drivers (CUDA driver included).
# - jetson-nano-open-linux (iot-lab-open-linux-jetson-nano): open Linux
#   node, jetson-nano-base with the user shared directory, Docker on the NBD
#   disk of the node and the NVIDIA container runtime.
#
# Platform: linux/arm64.

ARG UBUNTU_RELEASE=18.04

#
# jetson-nano-base: netbooted node system and Jetson Linux
#
FROM ubuntu:${UBUNTU_RELEASE} AS jetson-nano-base

# Jetson Linux release and SoC of the Nano (Tegra X1) in the NVIDIA apt
# repository
ARG L4T_RELEASE=r32.6
ARG L4T_SOC=t210

ENV DEBIAN_FRONTEND=noninteractive
ENV LC_ALL=C.UTF-8
ENV LANG=C.UTF-8

LABEL maintainer="IoT-LAB <admin@iot-lab.info>"

COPY jetson-nano/base/files/etc/apt/preferences.d/iotlab-no-systemd-sysv \
    /etc/apt/preferences.d/iotlab-no-systemd-sysv

# System of a netbooted node. The updates first: the dpkg of the release
# (1.19.0.5ubuntu2.3) can't unpack the zstd compressed NVIDIA packages
# (nvidia-l4t-kernel-headers), the updated one can. No systemd-sysv:
# /sbin/init is the overlay init script of the image.
RUN apt-get update && \
    apt-get dist-upgrade -y && \
    apt-get install -y --no-install-recommends \
        bash-completion \
        busybox-static \
        ca-certificates \
        chrony \
        curl \
        dbus \
        # link diagnostics (speed, duplex, CRC counters of eth0)
        ethtool \
        file \
        iproute2 \
        iputils-ping \
        kmod \
        less \
        locales \
        logrotate \
        netbase \
        nfs-common \
        openssh-client \
        openssh-server \
        procps \
        psmisc \
        python3 \
        sudo \
        systemd \
        udev \
        usbutils \
        vim-tiny \
        && \
    rm -rf /var/lib/apt/lists/*

# Jetson Linux from the NVIDIA apt repository: kernel (/boot/Image and its
# modules), initrd (/boot/initrd, mounts the NFS root), firmware, drivers
# and CUDA driver (libcuda), tools (tegrastats, nvpmodel). The marker file
# skips the platform checks and the boot firmware update of their
# installation scripts: no Jetson here, and the nodes never flash their
# boot firmware from the image (kept for the package updates on the
# nodes). Left out: boot firmware (nvidia-l4t-bootloader, the QSPI flash
# images), kernel headers (nvidia-l4t-kernel-headers: building kernel
# modules on the node, and its zstd archive fails to unpack under emulation
# in the build), desktop, multimedia and camera stacks, first boot setup
# (oem-config).
ADD --checksum=sha256:576f852981855e5c6cfb9b625ffb51b984ca451f1181b2e70435b005034fad55 \
    https://repo.download.nvidia.com/jetson/jetson-ota-public.asc \
    /etc/apt/trusted.gpg.d/jetson-ota-public.asc
RUN chmod 644 /etc/apt/trusted.gpg.d/jetson-ota-public.asc && \
    printf '%s\n' \
        "deb https://repo.download.nvidia.com/jetson/common ${L4T_RELEASE} main" \
        "deb https://repo.download.nvidia.com/jetson/${L4T_SOC} ${L4T_RELEASE} main" \
        > /etc/apt/sources.list.d/iotlab-nvidia.list && \
    mkdir -p /opt/nvidia/l4t-packages && \
    touch /opt/nvidia/l4t-packages/.nv-l4t-disable-boot-fw-update-in-preinstall && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        jetson-gpio-common \
        nvidia-l4t-3d-core \
        nvidia-l4t-configs \
        nvidia-l4t-core \
        nvidia-l4t-cuda \
        nvidia-l4t-firmware \
        nvidia-l4t-gputools \
        nvidia-l4t-init \
        nvidia-l4t-initrd \
        nvidia-l4t-jetson-io \
        nvidia-l4t-kernel \
        nvidia-l4t-kernel-dtbs \
        nvidia-l4t-libvulkan \
        nvidia-l4t-tools \
        nvidia-l4t-wayland \
        nvidia-l4t-x11 \
        nvidia-l4t-xusb-firmware \
        python3-jetson-gpio \
        && \
    # services of nvidia-l4t-init a netbooted node doesn't run: boot
    # firmware (QSPI) configuration and update, USB device mode of the
    # micro-USB port (network and storage gadget for flashing)
    rm -f /etc/systemd/system/multi-user.target.wants/nv-l4t-bootloader-config.service \
        /etc/systemd/system/multi-user.target.wants/nv-l4t-usb-device-mode.service && \
    # nvidia-l4t-apt-source (dependency) installs the same repository with
    # the SoC to fill in at installation on a Jetson
    if [ -f /etc/apt/sources.list.d/nvidia-l4t-apt-source.list ]; then \
        sed -i "s/<SOC>/${L4T_SOC}/" /etc/apt/sources.list.d/nvidia-l4t-apt-source.list && \
        rm /etc/apt/sources.list.d/iotlab-nvidia.list; \
    fi && \
    rm -rf /var/lib/apt/lists/*

# Kernel and initrd, gathered in /boot/iotlab/jetson-nano (copied to the
# TFTP server, as the kernels of the base image), with the U-Boot scripts
# that load them (jetson-nano/boot): boot.scr.uimg, the first stage at the
# root of the TFTP server (dhcp boot target of U-Boot), and boot.scr, the
# second stage, with the CRC32 of this kernel and initrd. The device tree is
# the one of the boot firmware of the board, passed on by U-Boot.
COPY jetson-nano/boot/ /tmp/boot/
RUN mkdir -p /boot/iotlab/jetson-nano && \
    cp /boot/Image /boot/initrd /boot/iotlab/jetson-nano/ && \
    crc32() { python3 -c 'import sys, zlib; print("{:08x}".format(zlib.crc32(open(sys.argv[1], "rb").read()) & 0xffffffff))' "$1"; } && \
    sed -e "s/@KERNEL_CRC@/$(crc32 /boot/iotlab/jetson-nano/Image)/" \
        -e "s/@INITRD_CRC@/$(crc32 /boot/iotlab/jetson-nano/initrd)/" \
        /tmp/boot/boot.cmd.in > /tmp/boot/boot.cmd && \
    ! grep -q @ /tmp/boot/boot.cmd && \
    apt-get update && \
    apt-get install -y --no-install-recommends u-boot-tools && \
    mkimage -A arm64 -O linux -T script -C none -n "IoT-LAB Jetson first stage" \
        -d /tmp/boot/boot-dhcp.cmd /boot/iotlab/jetson-nano/boot.scr.uimg && \
    mkimage -A arm64 -O linux -T script -C none -n "IoT-LAB Jetson second stage" \
        -d /tmp/boot/boot.cmd /boot/iotlab/jetson-nano/boot.scr && \
    apt-get purge -y u-boot-tools && \
    apt-get autoremove -y && \
    rm -rf /tmp/boot /var/lib/apt/lists/*

# Boot and services configuration: overlay init and boot time setup of the
# base image (base/files), Jetson specific files
COPY base/files/usr/sbin/init /sbin/init
COPY base/files/usr/sbin/iotlab-boot-setup base/files/usr/sbin/iotlab-dhcp-dns /usr/sbin/
COPY base/files/etc/systemd/system/ /etc/systemd/system/
COPY base/files/etc/systemd/journald.conf.d/ /etc/systemd/journald.conf.d/
COPY jetson-nano/base/files/ /
RUN systemctl enable iotlab-boot-setup.service iotlab-ssh-hostkeys.service \
        chrony.service ssh.service && \
    # part of systemd on Ubuntu 18.04: chrony is the time client, the DNS
    # servers come from the kernel DHCP configuration (iotlab-boot-setup)
    systemctl mask systemd-timesyncd.service && \
    systemctl disable systemd-resolved.service && \
    # the kernel configures eth0 for the NFS root: keep the kernel interface
    # names and never touch the network
    mkdir -p /etc/systemd/network && \
    ln -sf /dev/null /etc/systemd/network/99-default.link && \
    # mount points of the overlay init (/sbin/init)
    mkdir -p /overlay /mnt/oldroot && \
    # empty machine-id: generated at each boot, unique per node
    : > /etc/machine-id && \
    : > /etc/fstab && \
    rm -f /etc/ssh/ssh_host_* && \
    locale-gen en_US.UTF-8 && \
    # reboot, poweroff, halt and shutdown of systemd-sysv, which isn't
    # installed: it would replace /sbin/init (overlay init script)
    for cmd in reboot poweroff halt shutdown; do \
        ln -sf /bin/systemctl /sbin/$cmd; \
    done && \
    # the Docker image of Ubuntu forbids starting services from package
    # installations, a node runs them
    rm -f /usr/sbin/policy-rc.d

# Version of the base image, inherited by the images built on it
ARG BASE_VERSION=dev
LABEL org.iot-lab.linux-base.version="${BASE_VERSION}"

#
# jetson-nano-open-linux: open Linux node, base of the Jetson Nano images of
# the users
#
FROM jetson-nano-base AS jetson-nano-open-linux

# Docker: its storage (/var/lib/docker) can't be on the NFS root (overlay2),
# it is on the NBD disk of the node (iotlab-docker-disk.service, export
# "docker" of the NFS server). NVIDIA container runtime: containers get the
# GPU and the CUDA driver with --runtime nvidia (l4t.csv of
# nvidia-l4t-init). The CSV files of CUDA, cuDNN and TensorRT come with
# those SDKs, not in the image.
# policy-rc.d: no service started by the package installations of the build
RUN printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && \
    chmod 755 /usr/sbin/policy-rc.d && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        docker.io \
        nbd-client \
        nvidia-docker2 \
        && \
    rm -rf /var/lib/apt/lists/* && \
    rm -f /usr/sbin/policy-rc.d

# Open node setup, Docker disk and persistent journal of the open Linux
# images (open-linux-base)
COPY open-linux-base/files/usr/sbin/iotlab-open-node-setup /usr/sbin/iotlab-open-node-setup
COPY open-linux-base/files/usr/local/sbin/ /usr/local/sbin/
COPY open-linux-base/files/etc/systemd/system/iotlab-open-node-setup.service \
    open-linux-base/files/etc/systemd/system/iotlab-docker-disk.service \
    /etc/systemd/system/
COPY open-linux-base/files/etc/systemd/system/docker.service.d/ \
    /etc/systemd/system/docker.service.d/
COPY open-linux-base/files/etc/systemd/system/docker.socket.d/ \
    /etc/systemd/system/docker.socket.d/
COPY open-linux-base/files/etc/systemd/system/containerd.service.d/ \
    /etc/systemd/system/containerd.service.d/
COPY open-linux-base/files/etc/systemd/journald.conf.d/ /etc/systemd/journald.conf.d/
COPY open-linux-base/files/etc/profile.d/ /etc/profile.d/
COPY jetson-nano/open-linux/files/ /
RUN systemctl enable iotlab-open-node-setup.service iotlab-docker-disk.service && \
    # paths of the Yocto open images (/home/root/.ssh, /home/root/shared),
    # used by the experiment setup of the site hosts
    ln -s /root /home/root && \
    # The kernel, initrd and drivers of the node come from the TFTP server
    # (boot files of the image) and must match the NVIDIA libraries of the
    # image: an upgrade of the NVIDIA packages by a user (apt upgrade) would
    # break the GPU until the end of the experiment
    apt-mark hold $(dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n' 'nvidia-l4t-*' \
        | awk '$1 == "ii" { print $2 }')
