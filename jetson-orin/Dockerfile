# syntax=docker/dockerfile:1
#
# Netbooted root filesystems of the NVIDIA Jetson Orin nodes (Orin Nano,
# Orin NX, AGX Orin: Tegra T234), see README.md. Built from the root of the
# repository (base/files, open-linux-base/files):
#
#   docker buildx build -f jetson-orin/Dockerfile --platform linux/arm64 ...
#
# Ubuntu 22.04 like the Nano image is Ubuntu 18.04: the NVIDIA drivers of
# Jetson Linux R36 (JetPack 6, kernel 5.15) are built for it.
#
# The boards boot through their UEFI firmware: PXE, then GRUB (grubaa64.efi
# of the image), which loads the kernel and the initrd of the image over
# TFTP (jetson-orin/boot).
#
# Targets (images):
# - jetson-orin-base (iot-lab-linux-base-jetson-orin): netbooted node system
#   (overlay init and boot time setup of the base image), Jetson Linux
#   kernel, initrd, firmware and drivers (CUDA driver included), GRUB
#   network boot files.
# - jetson-orin-open-linux (iot-lab-open-linux-jetson-orin): open Linux
#   node, jetson-orin-base with the user shared directory, Docker on the NBD
#   disk of the node and the NVIDIA container toolkit.
#
# Platform: linux/arm64.

ARG UBUNTU_RELEASE=22.04

#
# jetson-orin-base: netbooted node system and Jetson Linux
#
FROM ubuntu:${UBUNTU_RELEASE} AS jetson-orin-base

# Jetson Linux release and SoC of the Orin boards (Tegra T234) in the NVIDIA
# apt repository. The boards must be flashed with this release (UEFI
# firmware and device tree of the QSPI flash).
ARG L4T_RELEASE=r36.4
ARG L4T_SOC=t234

ENV DEBIAN_FRONTEND=noninteractive
ENV LC_ALL=C.UTF-8
ENV LANG=C.UTF-8

LABEL maintainer="IoT-LAB <admin@iot-lab.info>"

COPY jetson-orin/base/files/etc/apt/preferences.d/iotlab-no-systemd-sysv \
    /etc/apt/preferences.d/iotlab-no-systemd-sysv

# System of a netbooted node. No systemd-sysv: /sbin/init is the overlay
# init script of the image. binutils (strings) and cpio: nv-update-initrd,
# which adds the kernel modules of the image to the NVIDIA initrd.
RUN apt-get update && \
    apt-get dist-upgrade -y && \
    apt-get install -y --no-install-recommends \
        bash-completion \
        binutils \
        busybox-static \
        ca-certificates \
        chrony \
        cpio \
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
# modules, the out of tree ones included: Ethernet, display, GPU), initrd
# (/boot/initrd, mounts the NFS root), firmware, drivers and CUDA driver
# (libcuda), tools (tegrastats, nvpmodel). The marker file skips the
# platform checks and the boot firmware update of their installation
# scripts: no Jetson here, and the nodes never flash their boot firmware
# from the image. Left out: boot firmware (nvidia-l4t-bootloader), kernel
# headers, desktop, multimedia and camera stacks, first boot setup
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
        nvidia-l4t-3d-core \
        nvidia-l4t-configs \
        nvidia-l4t-core \
        nvidia-l4t-cuda \
        nvidia-l4t-display-kernel \
        nvidia-l4t-firmware \
        nvidia-l4t-init \
        nvidia-l4t-initrd \
        nvidia-l4t-jetson-io \
        nvidia-l4t-kernel \
        nvidia-l4t-kernel-dtbs \
        nvidia-l4t-kernel-oot-modules \
        nvidia-l4t-nvfancontrol \
        nvidia-l4t-nvml \
        nvidia-l4t-nvpmodel \
        # OP-TEE client: nvluks-srv-app, required in the initrd by
        # nv-update-initrd (binlist)
        nvidia-l4t-optee \
        nvidia-l4t-tools \
        nvidia-l4t-xusb-firmware \
        && \
    # services of nvidia-l4t-init a netbooted node doesn't run: boot
    # firmware configuration and update, USB device mode of the USB-C port
    # (network and storage gadget for flashing)
    rm -f /etc/systemd/system/multi-user.target.wants/nv-l4t-bootloader-config.service \
        /etc/systemd/system/multi-user.target.wants/nv-l4t-usb-device-mode.service && \
    # nvidia-l4t-apt-source (dependency) installs the same repository with
    # the SoC to fill in at installation on a Jetson
    if [ -f /etc/apt/sources.list.d/nvidia-l4t-apt-source.list ]; then \
        sed -i "s/<SOC>/${L4T_SOC}/" /etc/apt/sources.list.d/nvidia-l4t-apt-source.list && \
        rm /etc/apt/sources.list.d/iotlab-nvidia.list; \
    fi && \
    # the initrd of the package has the Realtek drivers only (Orin Nano and
    # NX carrier boards): add the modules of the image (nvethernet of the
    # AGX Orin, PCIe), as on a Jetson after an update
    nv-update-initrd && \
    gunzip -c /boot/initrd | cpio -t --quiet | grep -q 'nvethernet\.ko$' && \
    rm -rf /var/lib/apt/lists/*

# Network boot files, gathered in /boot/iotlab/jetson-orin (copied to the
# TFTP server, as the kernels of the base image): the kernel and the
# initrd, grubaa64.efi, the file the UEFI firmware loads over PXE (DHCP
# filename <node address>/grubaa64.efi) with the first stage of the boot
# configuration (jetson-orin/boot/grub-early.cfg), and grub.cfg, the second
# stage, which loads the kernel and the initrd.
COPY jetson-orin/boot/ /tmp/boot/
RUN mkdir -p /boot/iotlab/jetson-orin && \
    # NFS root branch of the NVIDIA initrd: wait for the network interface
    # (jetson-orin/boot/patch-initrd), patched in /boot/initrd so that an
    # nv-update-initrd on the node keeps it
    /tmp/boot/patch-initrd /boot/initrd && \
    cp /boot/Image /boot/initrd /tmp/boot/grub.cfg /boot/iotlab/jetson-orin/ && \
    apt-get update && \
    apt-get install -y --no-install-recommends grub-efi-arm64-bin && \
    grep -v -e '^#' -e '^$' /tmp/boot/grub-early.cfg > /tmp/boot/early.cfg && \
    grub-mkimage -O arm64-efi -o /boot/iotlab/jetson-orin/grubaa64.efi \
        -p /grub -c /tmp/boot/early.cfg \
        configfile echo efinet eval linux net normal reboot sleep test tftp true && \
    apt-get purge -y grub-efi-arm64-bin grub-common && \
    apt-get autoremove -y && \
    rm -rf /tmp/boot /var/lib/apt/lists/*

# Boot and services configuration: overlay init and boot time setup of the
# base image (base/files), Orin specific files
COPY base/files/usr/sbin/init /sbin/init
COPY base/files/usr/sbin/iotlab-boot-setup base/files/usr/sbin/iotlab-dhcp-dns /usr/sbin/
COPY base/files/etc/systemd/system/ /etc/systemd/system/
COPY base/files/etc/systemd/journald.conf.d/ /etc/systemd/journald.conf.d/
COPY jetson-orin/base/files/ /
RUN systemctl enable iotlab-boot-setup.service iotlab-ssh-hostkeys.service \
        chrony.service ssh.service && \
    # part of systemd on Ubuntu: chrony is the time client, the DNS servers
    # come from the DHCP configuration (iotlab-boot-setup)
    systemctl mask systemd-timesyncd.service && \
    systemctl disable systemd-resolved.service && \
    # first boot setup of a flashed Jetson (nvfb: desktop tweaks, apt source
    # of the SoC, ssh host keys, with an endless retry loop): every root
    # filesystem of a node is new, the image is set up at its build
    systemctl disable nvfb-early.service nvfb.service && \
    rm -f /etc/nv/nvfirstboot && \
    # no desktop: console only (NVIDIA sets the graphical target, weston)
    systemctl disable nvweston.service && \
    systemctl set-default multi-user.target && \
    # the initrd configures eth0 for the NFS root: keep the kernel interface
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
# jetson-orin-open-linux: open Linux node, base of the Jetson Orin images of
# the users
#
FROM jetson-orin-base AS jetson-orin-open-linux

# Docker: its storage (/var/lib/docker) can't be on the NFS root (overlay2),
# it is on the NBD disk of the node (iotlab-docker-disk.service, export
# "docker" of the NFS server). NVIDIA container toolkit: containers get the
# GPU and the CUDA driver with --runtime nvidia (CSV mode of the Jetson
# boards, l4t.csv of nvidia-l4t-init). The CSV files of CUDA, cuDNN and
# TensorRT come with those SDKs, not in the image.
# policy-rc.d: no service started by the package installations of the build
RUN printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && \
    chmod 755 /usr/sbin/policy-rc.d && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        docker.io \
        e2fsprogs \
        nbd-client \
        nvidia-container-toolkit \
        && \
    nvidia-ctk runtime configure --runtime=docker && \
    # iptables of Ubuntu 22.04 defaults to its nf_tables back end, which
    # needs nft_compat for the xtables matches of Docker (addrtype): the
    # NVIDIA kernel has no nft_compat, dockerd fails to create its NAT
    # rules. The legacy back end only needs ip_tables, iptable_nat,
    # xt_addrtype... modules of the kernel.
    update-alternatives --set iptables /usr/sbin/iptables-legacy && \
    update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy && \
    rm -rf /var/lib/apt/lists/* && \
    rm -f /usr/sbin/policy-rc.d

# Open node setup, Docker disk and persistent journal of the open Linux
# images (open-linux-base), GPU test of the Nano image (PTX JIT compiled by
# the CUDA driver for the GPU of the board)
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
COPY jetson-nano/open-linux/files/usr/local/bin/iotlab-gpu-test /usr/local/bin/iotlab-gpu-test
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
