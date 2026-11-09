# syntax=docker/dockerfile:1
#
# Netbooted Debian root filesystems of the IoT-LAB nodes, see README.md.
#
# Targets (images):
# - base (iot-lab-linux-base): netbooted node system (systemd, overlay init,
#   boot time setup), kernels and boot files of every board, the flashers
#   (openocd) and the gateway code (iotlab_flash, serial_redirection). Base
#   of the gateway images (iot-lab-gateway, which adds the gateway only
#   tools: control_node_serial, Fluent Bit...) and of the open Linux images.
# - open-linux-base (iot-lab-open-linux-base): base and what an open Linux
#   node needs to work (user shared directory, IPv6, open node idle firmware
#   and serial redirection). Base of the open Linux images, including the
#   images of the users.
# - open-linux-iotlab (iot-lab-open-linux-iotlab): official IoT-LAB open
#   Linux image, open-linux-base and the environment of the users.
#
# Platforms: linux/arm/v7 (A8, Raspberry Pi 2/3/4), linux/arm64 (Raspberry
# Pi 5).

ARG DEBIAN_RELEASE=trixie

# Optional inputs of the base target, empty unless given as named build
# contexts, used for linux/arm/v7 only:
#   a8-kernel: deploy directory of the iot-lab-yocto a8 target (uImage and
#              modules-var-som-am35.tgz)
#   a8-kernel-mtd-rw: deploy directory of the a8 kernel with writable NAND
#              partitions (uImage, make TARGET=a8 build-kernel-mtd-rw)
FROM scratch AS a8-kernel
FROM scratch AS a8-kernel-mtd-rw

#
# tools: the tools of every node not packaged in Debian, built from pinned
# revisions and installed under /out: openocd (flash of the open nodes, of
# the M3 of the open A8), and the gateway code wheel (/wheels). The tools
# of the gateways only (control_node_serial, Fluent Bit, oml2, ftdi-utils,
# edbg, ykush, mjpg-streamer, cc2538-bsl, pycom-utils) are built by the
# iot-lab-gateway Dockerfile. The stage runs on the platform of the build
# machine and cross-compiles for the target platform: no compilation under
# emulation.
#
FROM --platform=$BUILDPLATFORM debian:${DEBIAN_RELEASE} AS tools

ARG TARGETARCH

# openocd main revision, nRF54L support
ARG OPENOCD_REV=5088db4c9154ca833c6d558381074b33672e127a
# openocd for the m3, a8-m3 and control nodes only
ARG OPENOCD_LEGACY_REV=7c88e76a76588fa0e3ab645adfc46e8baff6a3e4
# libjaylink >= 0.5.0 knows the USB PIDs of recent J-Link OB firmwares
# (0x1025 nRF52840-DK, 0x1069 nRF54L15-DK)
ARG LIBJAYLINK_REV=0.5.0
# gateway code (iotlab_flash, serial_redirection, udev rules)
ARG GATEWAY_CODE_REV=e78d724e2276907603d13dc0ff7e39cac215dcef

# Toolchain of the target: /etc/cross.env, sourced by the build steps
RUN case "$TARGETARCH" in \
        amd64) arch=amd64; host=x86_64-linux-gnu; processor=x86_64 ;; \
        arm) arch=armhf; host=arm-linux-gnueabihf; processor=arm ;; \
        arm64) arch=arm64; host=aarch64-linux-gnu; processor=aarch64 ;; \
        *) echo "unsupported target architecture: $TARGETARCH"; exit 1 ;; \
    esac; \
    cmake_cross=""; \
    if [ "$arch" != "$(dpkg --print-architecture)" ]; then \
        cmake_cross="-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=$processor"; \
    fi; \
    printf '%s\n' \
        "DEB_HOST_ARCH=$arch" \
        "HOST=$host" \
        "CMAKE_CROSS=\"$cmake_cross\"" \
        "export CC=$host-gcc CXX=$host-g++" \
        "export PKG_CONFIG_LIBDIR=/usr/lib/$host/pkgconfig:/usr/share/pkgconfig" \
        > /etc/cross.env

# Build tools for the build machine, libraries for the target
RUN . /etc/cross.env && \
    if [ "$DEB_HOST_ARCH" != "$(dpkg --print-architecture)" ]; then \
        dpkg --add-architecture "$DEB_HOST_ARCH"; \
        cross_toolchain="crossbuild-essential-$DEB_HOST_ARCH"; \
    fi && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        autoconf \
        automake \
        bison \
        build-essential \
        ca-certificates \
        cmake \
        flex \
        git \
        gnulib \
        libtool \
        pkgconf \
        # gateway code wheel
        python3 \
        python3-pip \
        texinfo \
        u-boot-tools \
        $cross_toolchain \
        libftdi1-dev:$DEB_HOST_ARCH \
        libhidapi-dev:$DEB_HOST_ARCH \
        libudev-dev:$DEB_HOST_ARCH \
        libusb-1.0-0-dev:$DEB_HOST_ARCH \
        && \
    rm -rf /var/lib/apt/lists/*

# These tools predate GCC 14, which turns some old C idioms into errors
ENV CFLAGS="-O2 -fcommon -Wno-error=implicit-function-declaration -Wno-error=incompatible-pointer-types -Wno-error=int-conversion"

WORKDIR /src

# git_checkout <url> <revision> <directory>
RUN printf '%s\n' \
        '#!/bin/sh' \
        'set -e' \
        'git clone --quiet "$1" "$3"' \
        'git -C "$3" checkout --quiet "$2"' \
        > /usr/local/bin/git_checkout && \
    chmod 755 /usr/local/bin/git_checkout

# openocd: /usr/local/bin/openocd (main revision) for the open nodes and
# /opt/openocd-legacy for the m3, a8-m3 and control nodes, the paths used
# by the gateway code. /opt/openocd-dev is a link to openocd-legacy: the path
# of the gateway code of GATEWAY_CODE_REV (before iot-lab-gateway 27618f8),
# used by iotlab_flash and iotlab-flash-idle to flash the A8-M3 of the open
# A8. Remove it once GATEWAY_CODE_REV has 27618f8.
RUN . /etc/cross.env && \
    git_checkout https://github.com/openocd-org/openocd.git ${OPENOCD_REV} openocd && \
    cd openocd && ./bootstrap with-submodules && \
    git -C src/jtag/drivers/libjaylink fetch --quiet --tags && \
    git -C src/jtag/drivers/libjaylink checkout --quiet ${LIBJAYLINK_REV} && \
    ./configure --host="$HOST" --prefix=/usr/local --disable-werror \
        --enable-internal-jimtcl --enable-internal-libjaylink \
        --enable-ftdi --enable-cmsis-dap --enable-hidapi-libusb --enable-jlink && \
    make -j"$(nproc)" && make DESTDIR=/out install

RUN . /etc/cross.env && \
    git_checkout https://github.com/openocd-org/openocd.git ${OPENOCD_LEGACY_REV} openocd-legacy && \
    cd openocd-legacy && ./bootstrap && \
    ./configure --host="$HOST" --prefix=/opt/openocd-legacy --disable-werror \
        --enable-ftdi --enable-cmsis-dap --enable-hidapi-libusb --enable-jlink && \
    make -j"$(nproc)" && make DESTDIR=/out install && \
    ln -s openocd-legacy /out/opt/openocd-dev

# Gateway code: wheel (pure python, installed in base) and udev rules
RUN git_checkout https://github.com/iot-lab/iot-lab-gateway.git ${GATEWAY_CODE_REV} iot-lab-gateway && \
    pip wheel --no-deps --wheel-dir /wheels ./iot-lab-gateway && \
    install -D -m 644 -t /out/etc/udev/rules.d iot-lab-gateway/bin/rules.d/*.rules

# Second stage U-Boot script of the Raspberry Pi 2/3/4, built on the build
# machine
FROM --platform=$BUILDPLATFORM debian:${DEBIAN_RELEASE} AS boot-files
RUN apt-get update && \
    apt-get install -y --no-install-recommends u-boot-tools && \
    rm -rf /var/lib/apt/lists/*
COPY base/boot/rpi-uboot.cmd /src/
RUN mkdir -p /boot-files && \
    mkimage -A arm -O linux -T script -C none -n "IoT-LAB node" \
        -d /src/rpi-uboot.cmd /boot-files/rpi-uboot.scr

#
# base: netbooted node system
#
FROM debian:${DEBIAN_RELEASE} AS base

ARG DEBIAN_RELEASE
ARG RASPBERRYPI_ARCHIVE=http://archive.raspberrypi.com/debian

ENV DEBIAN_FRONTEND=noninteractive
ENV LC_ALL=C.UTF-8
ENV LANG=C.UTF-8

LABEL maintainer="IoT-LAB <admin@iot-lab.info>"

# Kernels of the Raspberry Pi come from the Raspberry Pi archive, pinned so
# that only the packages explicitly requested come from it. Its signing key
# comes from the raspberrypi-archive-keyring package (the raspberrypi.gpg.key
# file of the archive has binding signatures rejected by the trixie apt
# policy).
ARG RASPBERRYPI_KEYRING=raspberrypi-archive-keyring_2025.1+rpt1_all.deb
COPY base/files/etc/apt/preferences.d/raspberrypi /etc/apt/preferences.d/raspberrypi
ADD --checksum=sha256:2e727149d7acb8cc7f604e66d0049161039c8aa1eaf1175e54f9e69d963d60e4 \
    https://archive.raspberrypi.com/debian/pool/main/r/raspberrypi-archive-keyring/${RASPBERRYPI_KEYRING} \
    /tmp/${RASPBERRYPI_KEYRING}
RUN dpkg -i /tmp/${RASPBERRYPI_KEYRING} && \
    rm /tmp/${RASPBERRYPI_KEYRING} && \
    printf '%s\n' \
        "Types: deb" \
        "URIs: ${RASPBERRYPI_ARCHIVE}" \
        "Suites: ${DEBIAN_RELEASE}" \
        "Components: main" \
        "Signed-By: /usr/share/keyrings/raspberrypi-archive-keyring.pgp" \
        > /etc/apt/sources.list.d/raspberrypi.sources

# System of a netbooted node. No systemd-sysv: /sbin/init is the overlay
# init script of the image
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        busybox-static \
        ca-certificates \
        chrony \
        iproute2 \
        iputils-ping \
        kmod \
        less \
        # en_US.UTF-8, the locale ssh clients usually pass (LC_ALL, LANG)
        locales \
        # runtime of openocd and of the gateway code
        avrdude \
        libftdi1-2 \
        libhidapi-hidraw0 \
        libhidapi-libusb0 \
        libssl3t64 \
        libudev1 \
        libusb-1.0-0 \
        python3-bottle \
        python3-intelhex \
        python3-libgpiod \
        python3-paste \
        python3-pyelftools \
        python3-serial \
        socat \
        # fw_printenv, fw_setenv (A8 U-Boot environment, /etc/fw_env.config)
        libubootenv-tool \
        logrotate \
        # flash_erase, nandwrite, nanddump (A8 NAND)
        mtd-utils \
        nfs-common \
        openssh-client \
        openssh-server \
        procps \
        psmisc \
        python3 \
        python3-pip \
        sudo \
        systemd \
        udev \
        usbutils \
        vim-tiny \
        && \
    rm -rf /var/lib/apt/lists/*

# Kernels, device trees and boot files, gathered per board in
# /boot/iotlab/<type> (copied to the site TFTP server by iot-lab-install).
# INITRD=No: no initramfs, the kernel mounts its NFS root itself (and the
# initramfs generation fails under emulation).
COPY --from=boot-files /boot-files/rpi-uboot.scr /tmp/rpi-uboot.scr
COPY base/boot/rpi5/config.txt /tmp/rpi5-config.txt
COPY --from=a8-kernel / /tmp/a8-kernel/
COPY --from=a8-kernel-mtd-rw / /tmp/a8-kernel-mtd-rw/
RUN set -eu; \
    rpi_boot() { \
        flavour=$1; target=$2; kernel=$3; dtbs=$4; \
        mkdir -p /boot/iotlab/$target; \
        cp /boot/vmlinuz-*-rpi-$flavour /boot/iotlab/$target/$kernel; \
        # device trees: /usr/lib/modules/<version>/dtb (armhf) or
        # dtb/broadcom (arm64), overlays in dtb/overlays
        find /usr/lib/modules/*-rpi-$flavour/dtb -name "$dtbs" \
            -exec cp {} /boot/iotlab/$target/ \; ; \
    }; \
    apt-get update; \
    case "$(dpkg --print-architecture)" in \
    armhf) \
        # Raspberry Pi 2 and 3: v7 kernel. Raspberry Pi 4: v7l kernel, the
        # only 32-bit kernel with its Ethernet driver (genet), not in the
        # trixie Raspberry Pi archive: taken from its bookworm suite, used
        # for this package only (32-bit U-Boot of the SD cards)
        INITRD=No apt-get install -y --no-install-recommends linux-image-rpi-v7; \
        rpi_boot v7 rpi2 zImage 'bcm27*.dtb'; \
        rpi_boot v7 rpi3 zImage 'bcm27*.dtb'; \
        printf '%s\n' \
            "Types: deb" \
            "URIs: ${RASPBERRYPI_ARCHIVE}" \
            "Suites: bookworm" \
            "Components: main" \
            "Signed-By: /usr/share/keyrings/raspberrypi-archive-keyring.pgp" \
            > /etc/apt/sources.list.d/raspberrypi-bookworm.sources; \
        apt-get update; \
        INITRD=No apt-get install -y --no-install-recommends linux-image-rpi-v7l; \
        rm /etc/apt/sources.list.d/raspberrypi-bookworm.sources; \
        mkdir -p /boot/iotlab/rpi4/overlays; \
        cp /boot/vmlinuz-*-rpi-v7l /boot/iotlab/rpi4/zImage; \
        # device trees of the bookworm kernel packages: /usr/lib/linux-image-<version>
        cp /usr/lib/linux-image-*-rpi-v7l/bcm2711*.dtb /boot/iotlab/rpi4/; \
        cp /usr/lib/linux-image-*-rpi-v7l/overlays/rpi-poe.dtbo /boot/iotlab/rpi4/overlays/; \
        for target in rpi2 rpi3 rpi4; do \
            cp /tmp/rpi-uboot.scr /boot/iotlab/$target/boot.scr; \
        done; \
        # device tree overlays applied by the second stage script (uEnv.txt):
        # the PoE HAT fan on the Raspberry Pi 4, none on the 2 and 3
        printf 'overlays=\n' > /boot/iotlab/rpi2/uEnv.txt; \
        printf 'overlays=\n' > /boot/iotlab/rpi3/uEnv.txt; \
        printf 'overlays=rpi-poe\n' > /boot/iotlab/rpi4/uEnv.txt; \
        mkdir -p /boot/iotlab/a8; \
        if [ -e /tmp/a8-kernel/uImage ]; then \
            cp -L /tmp/a8-kernel/uImage /boot/iotlab/a8/uImage; \
        fi; \
        if [ -e /tmp/a8-kernel-mtd-rw/uImage ]; then \
            cp -L /tmp/a8-kernel-mtd-rw/uImage /boot/iotlab/a8/uImage-mtd-rw; \
        fi; \
        if [ -e /tmp/a8-kernel/modules-var-som-am35.tgz ]; then \
            tar -xzf /tmp/a8-kernel/modules-var-som-am35.tgz -C /; \
        fi; \
        ;; \
    arm64) \
        INITRD=No apt-get install -y --no-install-recommends linux-image-rpi-2712; \
        rpi_boot 2712 rpi5 Image 'bcm2712*.dtb'; \
        cp -r /usr/lib/modules/*-rpi-2712/dtb/overlays /boot/iotlab/rpi5/overlays; \
        cp /tmp/rpi5-config.txt /boot/iotlab/rpi5/config.txt; \
        ;; \
    *) \
        echo "unsupported architecture $(dpkg --print-architecture)"; exit 1 ;; \
    esac; \
    rm -rf /tmp/rpi-uboot.scr /tmp/rpi5-config.txt /tmp/a8-kernel /tmp/a8-kernel-mtd-rw \
        /boot/vmlinuz-* /boot/initrd.img-* /boot/System.map-* /boot/config-* \
        /vmlinuz /vmlinuz.old /initrd.img /initrd.img.old \
        /var/lib/apt/lists/*

# openocd and gateway code (iotlab_flash, serial_redirection),
# to flash and reach the nodes. www-data runs the gateway server on the
# gateways: serial ports, home for its ssh keys.
COPY --from=tools /out/ /
COPY --from=tools /wheels/ /tmp/wheels/
RUN ldconfig && \
    pip install --no-cache-dir --no-deps --break-system-packages /tmp/wheels/*.whl && \
    rm -rf /tmp/wheels && \
    usermod -a -G dialout,plugdev www-data && \
    install -d -o www-data -g www-data -m 755 /var/www && \
    install -d -o www-data -g www-data -m 700 /var/www/.ssh

# Boot and services configuration
COPY base/files/ /
RUN systemctl enable iotlab-boot-setup.service iotlab-ssh-hostkeys.service \
        chrony.service ssh.service && \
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
    sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen && \
    locale-gen && \
    # reboot, poweroff, halt and shutdown of systemd-sysv, which isn't
    # installed: it would replace /sbin/init (overlay init script)
    for cmd in reboot poweroff halt shutdown; do \
        ln -s /usr/bin/systemctl /usr/sbin/$cmd; \
    done

# Version of the base image, inherited by the images built on it (open
# Linux images of the users included): the site hosts boot the kernels of
# the base version deployed on the site, with the kernel modules of the
# image, so they accept an open Linux image only if it is built on this
# base version.
ARG BASE_VERSION=dev
LABEL org.iot-lab.linux-base.version="${BASE_VERSION}"

#
# open-linux-base: base and what an open Linux node needs to work, base of
# the open Linux images (official and of the users)
#
FROM base AS open-linux-base

# Docker: its storage (/var/lib/docker) can't be on the NFS root (overlay2),
# it is on the NBD disk of the node (iotlab-docker-disk.service, export
# "docker" of the NFS server). Only on the node types with a Docker disk
# (Raspberry Pi 4 and 5, /var/local/config/docker_disk), not on the A8: its
# kernel has no cgroups, veth, bridge or NBD.
# policy-rc.d: no service started by the package installations of the build
RUN printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && \
    chmod 755 /usr/sbin/policy-rc.d && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        docker.io \
        e2fsprogs \
        nbd-client \
        && \
    rm -rf /var/lib/apt/lists/* && \
    rm -f /usr/sbin/policy-rc.d

COPY open-linux-base/files/ /
RUN systemctl enable iotlab-open-node-setup.service iotlab-flash-idle.service \
        iotlab-serial-redirection.service iotlab-docker-disk.service && \
    # paths of the Yocto open images (/home/root/.ssh, /home/root/shared),
    # used by the experiment setup of the site hosts
    ln -s /root /home/root

#
# open-linux-iotlab: official IoT-LAB open Linux image, environment of the
# users from the Yocto open A8 image
#
FROM open-linux-base AS open-linux-iotlab

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        bind9-dnsutils \
        bison \
        build-essential \
        cmake \
        curl \
        cython3 \
        default-jre-headless \
        file \
        flex \
        gdb \
        git \
        htop \
        i2c-tools \
        iptables \
        libboost-dev \
        libc-ares-dev \
        libcunit1-dev \
        libev-dev \
        libevent-dev \
        libjansson-dev \
        libpaho-mqtt-dev \
        libssl-dev \
        lsof \
        mosquitto \
        mosquitto-clients \
        openvpn \
        python3-cbor2 \
        python3-dev \
        python3-netifaces \
        python3-numpy \
        python3-paho-mqtt \
        python3-pycryptodome \
        python3-pydispatch \
        python3-yappi \
        python3-zmq \
        rsync \
        scons \
        screen \
        strace \
        tcpdump \
        tmux \
        valgrind \
        vim \
        wget \
        && \
    rm -rf /var/lib/apt/lists/*
