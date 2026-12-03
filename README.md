# iot-lab-open-linux

Netbooted Debian root filesystems of the IoT-LAB nodes, built as OCI
(Docker) images. They replace the Yocto images (iot-lab-yocto). The images
are not run as containers: iot-lab-install unpacks them on the site hosts
and the nodes boot them over NFS.

```
iot-lab-linux-base                 netbooted node system, kernels, node tools
 |-- iot-lab-gateway-rootfs        gateway server (iot-lab-gateway)
 `-- iot-lab-open-linux-base       open Linux node services
      |-- iot-lab-open-linux-iotlab    official IoT-LAB open Linux image
      `-- <user images>                FROM iot-lab-open-linux-base
```

| Target (Dockerfile) | Image                                  |
|---------------------|----------------------------------------|
| `base`              | `fitiotlab/iot-lab-linux-base`         |
| `open-linux-base`   | `fitiotlab/iot-lab-open-linux-base`    |
| `open-linux-iotlab` | `fitiotlab/iot-lab-open-linux-iotlab`  |

| Platform       | Boards                                     |
|----------------|--------------------------------------------|
| `linux/arm/v7` | A8 (var-som-am35), Raspberry Pi 2, 3 and 4 |
| `linux/arm64`  | Raspberry Pi 5                             |

## base

What every IoT-LAB node needs to boot and to drive its hardware, gateways
and open Linux nodes:

- Debian trixie with systemd (without `systemd-sysv`), sshd, chrony,
  nfs-common, the A8 NAND tools (`fw_printenv`, `fw_setenv`, mtd-utils).
- `/sbin/init` (`base/files/usr/sbin/init`): the kernel mounts the root
  filesystem over NFS.
  - writable root (open Linux nodes: per experiment writable root):
    systemd starts directly, the changes persist until the end of the
    experiment.
  - read-only root (gateways: read-only export shared by every gateway of a
    type): a RAM overlay (tmpfs) is stacked on top of it, everything written
    is lost at reboot.

  `iotlab.overlay=1|0` on the kernel command line forces or disables the
  overlay, `iotlab.overlay_size=` sets its size (25% of the RAM by default).
- `iotlab-boot-setup.service`: name resolution from the kernel DHCP
  configuration, `nfsserver` and `networkgateway` host names, chrony
  synchronized with the default router, node configuration directory
  (`/var/local/config`, NFS mount of `/iotlab/images/<address>/conf`), host
  name. The images add their own services after it.
- `iotlab-ssh-hostkeys.service`: generates the ssh host keys when the image
  has none.
- The network is configured by the kernel only (NFS root): no network
  manager, kernel interface names (`eth0`).
- The tools of every node, cross-compiled from pinned revisions (`tools`
  stage): openocd (main revision, `/usr/local`) and openocd-legacy
  (`/opt/openocd-legacy`, m3, a8-m3 and control nodes; `/opt/openocd-dev`
  links to it, the path of the gateway code of `GATEWAY_CODE_REV`), and the
  gateway code (`GATEWAY_CODE_REV` of iot-lab-gateway: `iotlab_flash`,
  `serial_redirection`, udev rules), used by the open A8 to flash its M3.
  The tools of the gateways only (control_node_serial, Fluent Bit, oml2,
  ftdi-utils, edbg, ykushcmd, mjpg-streamer, cc2538-bsl, pycom-utils) and
  the gateway server are added by the gateway images (iot-lab-gateway
  `rootfs` target): the base images don't build them.
- Label `org.iot-lab.linux-base.version` (the tag of the base image),
  inherited by the images built on it: the nodes boot the kernels of the
  base version deployed on the site, so an open Linux image must be built on
  that version for its kernel modules to match.
- Kernels and boot files per board in `/boot/iotlab/<type>`, copied to the
  site TFTP server by iot-lab-install:

  | Type       | Files                                                               |
  |------------|---------------------------------------------------------------------|
  | `a8`       | `uImage`, `uImage-mtd-rw` (writable NAND), from iot-lab-yocto        |
  | `rpi2/3/4` | `zImage` (`linux-image-rpi-v7`; rpi4: `linux-image-rpi-v7l` of the bookworm Raspberry Pi archive, the only 32-bit kernel with the Pi 4 Ethernet driver), `bcm27*.dtb`, `boot.scr` (second stage U-Boot script), `uEnv.txt` (device tree overlays it applies: `rpi-poe` on the rpi4, `overlays/rpi-poe.dtbo`) |
  | `rpi5`     | `Image` (`linux-image-rpi-2712`), `bcm2712*.dtb`, `overlays/`, `config.txt` (`rpi-poe` overlay) |

## open-linux-base

`base` and what an open Linux node needs to work in an experiment. The base
of the open Linux images, official and of the users:

- `iotlab-open-node-setup.service`: shared directory of the user of the
  experiment (`/root/shared`, NFS mount of `/iotlab/images/<address>/shared`)
  and IPv6 configuration of the node (`/var/local/config/ipv6`).
- `iotlab-flash-idle.service`: idle firmware on the open node of the Linux
  node at boot (e.g. the M3 of the A8, `linux_open_node_type` of the node
  configuration), `iotlab-serial-redirection.service`: its serial port on
  TCP port 20000.
- `/home/root` is a link to `/root`: the experiment setup of the site hosts
  (`start_stop_experiment`) writes the ssh keys of the user in
  `/home/root/.ssh` and mounts `/home/root/shared`, as with the Yocto images.
- Docker (`docker.io`), on the node types with a Docker disk only
  (Raspberry Pi 4 and 5 nodes without gateway, marker
  `/var/local/config/docker_disk` of the node configuration): it can't keep
  its storage on the NFS root (overlay2), `iotlab-docker-disk.service`
  connects the NBD export `docker` of `nfsserver` (one disk per node and
  experiment, chosen by the server from the node address), formats it on
  first use and mounts it on `/var/lib/docker` before `docker.service`.
  Docker, containerd and the Docker socket don't start without the marker
  (the A8 kernel has no cgroups, veth, bridge or NBD).
- Persistent journal (`/var/log/journal`, 64 MB at most, `open-node.conf`
  of `journald.conf.d`): it is on the root filesystem of the experiment,
  copied to the log directory of the experiment of the user at its end
  (`journalctl -D <directory>` to read it).

## open-linux-iotlab

The official IoT-LAB open Linux image: `open-linux-base` and the
environment of the Yocto open A8 image (build-essential, cmake, gdb,
valgrind, git, python3 with numpy, zmq, paho-mqtt, pycryptodome, scons...,
network tools, mosquitto, openvpn, a Java runtime).

Not in the image compared to the Yocto open A8 image: wpantund and
mosquitto-rsmb (not packaged in Debian), the python hkdf module (pure python,
`pip install hkdf` if needed); `cbor` is replaced by `cbor2`.

## Jetson Nano images

The NVIDIA Jetson Nano (P3450) nodes boot Jetson Linux R32 (kernel 4.9),
whose NVIDIA drivers are built for Ubuntu 18.04 only: their images are
Ubuntu 18.04, not Debian, with their own Dockerfile
(`jetson-nano/Dockerfile`, `linux/arm64`).

| Target (jetson-nano/Dockerfile) | Image                                      |
|---------------------------------|--------------------------------------------|
| `jetson-nano-base`              | `fitiotlab/iot-lab-linux-base-jetson-nano` |
| `jetson-nano-open-linux`        | `fitiotlab/iot-lab-open-linux-jetson-nano` |

- `jetson-nano-base`: the netbooted node system of `base` (overlay init
  `/sbin/init`, `iotlab-boot-setup`, ssh host keys at first boot), chrony
  synchronized with `networkgateway` (chrony 3.2 has no `sourcedir`), and
  Jetson Linux from the NVIDIA apt repository (`L4T_RELEASE`, `L4T_SOC`
  build arguments, `r32.6` and `t210` by default): kernel, initrd,
  firmware, drivers, CUDA driver, `tegrastats`. No desktop, multimedia or
  camera stack. The kernel and the initrd are in `/boot/iotlab/jetson-nano`
  (`Image`, `initrd`) with the U-Boot scripts that boot them
  (`jetson-nano/boot`): `boot.scr.uimg`, the first stage at the root of the
  TFTP server (dhcp boot target of U-Boot, the same for every node and
  version), and `boot.scr`, the second stage in the TFTP directory of the
  node, which loads the kernel and the initrd, checks them against their
  CRC32 (computed at the build) and loads them again on a failure. The
  device tree is the one of the boot firmware of the board. The initrd of
  NVIDIA mounts the NFS root: the `nfsroot=` options need `nolock` (no
  `rpc.statd` in the initrd).
- `jetson-nano-open-linux`: `jetson-nano-base`, the user shared directory
  and IPv6 setup of `open-linux-base` (`iotlab-open-node-setup`,
  `/home/root`), its Docker disk and persistent journal, Docker and the
  NVIDIA container runtime (`docker run --runtime nvidia` gives the GPU and
  the CUDA driver to the container), `iotlab-gpu-test` (runs a CUDA kernel
  through the CUDA driver). The node tools and the open node services of
  `open-linux-base` (idle firmware, serial redirection) are not in it.
- The NVIDIA packages (`nvidia-l4t-*`) are held (`apt-mark hold`): the
  kernel, the initrd and the drivers come from the boot files of the image
  and must match its NVIDIA libraries, `apt upgrade` on a node leaves them
  alone. The users install the other packages with apt as usual.
- The marker `/opt/nvidia/l4t-packages/.nv-l4t-disable-boot-fw-update-in-preinstall`
  stays in the image: package updates on the nodes never flash their boot
  firmware.
- Redistribution: the NVIDIA packages are installed unmodified from the
  NVIDIA repository (Jetson Linux license).

    $ make jetson-nano-open-linux        # or jetson-nano-base, push-jetson-nano-open-linux

The packages are installed under emulation (qemu user mode) on an x86
host, as for the other images.

## Jetson Orin images

The NVIDIA Jetson Orin nodes (Orin Nano, Orin NX, AGX Orin: Tegra T234)
boot Jetson Linux R36 (JetPack 6, kernel 5.15), built for Ubuntu 22.04:
`jetson-orin/Dockerfile`, `linux/arm64`.

| Target (jetson-orin/Dockerfile) | Image                                      |
|---------------------------------|--------------------------------------------|
| `jetson-orin-base`              | `fitiotlab/iot-lab-linux-base-jetson-orin` |
| `jetson-orin-open-linux`        | `fitiotlab/iot-lab-open-linux-jetson-orin` |

- `jetson-orin-base`: the netbooted node system of `base` (overlay init,
  `iotlab-boot-setup`, ssh host keys at first boot), chrony (`sourcedir
  /run/chrony-dhcp`), and Jetson Linux from the NVIDIA apt repository
  (`L4T_RELEASE`, `L4T_SOC` build arguments, `r36.4` and `t234` by
  default): kernel and its out of tree modules (Ethernet, display, GPU),
  initrd, firmware, drivers, CUDA driver, `tegrastats`, `nvpmodel`. The
  initrd of the package has the Realtek Ethernet drivers only:
  `nv-update-initrd` adds the modules of the image (`nvethernet` of the
  AGX Orin). No desktop, multimedia or camera stack.
- Network boot through the UEFI firmware of the board, in
  `/boot/iotlab/jetson-orin`: `grubaa64.efi`, a GRUB built from the
  Ubuntu modules with an embedded first stage (`jetson-orin/boot/grub-early.cfg`),
  loaded by the UEFI PXE client (DHCP filename `<node address>/grubaa64.efi`);
  `grub.cfg`, the second stage, which loads `Image` and `initrd` from the
  TFTP directory of the node and boots the kernel through its EFI stub,
  with the device tree of the firmware (the board must be flashed with the
  release of the image). The NFS root is the DHCP `root-path` option, read
  by GRUB; the NVIDIA initrd loads the Ethernet driver, runs dhclient on
  `eth0` and mounts it (`nolock`).
- The initrd waits for the network interface before configuring it, up to
  30 seconds (`jetson-orin/boot/patch-initrd`, applied to NVIDIA's init
  script at the build): on the Orin carrier boards the Realtek NIC is
  behind the last PCIe controller to probe, after the empty ones time out,
  later than the 5 seconds NVIDIA's initrd waits.
- Restrictions of the experiments (users are root on the node): no
  firmware runtime services (`efi=noruntime`: the boot order, the firmware
  variables and firmware updates can't be changed from Linux) and no kexec
  (set by the initrd, root can't enable it again). `grub.cfg` adds them
  unless the TFTP server has `iotlab-state/<node address>.cfg`, written by
  the experiment scripts of the site for the idle root filesystem (the
  administrators keep `efibootmgr` there). Not a full lockdown: NVIDIA's
  kernel has no lockdown, unsigned modules and `/dev/mem` stay possible.
- The kernel doesn't configure the network (the Ethernet drivers are
  modules): `/proc/net/pnp` has no DNS servers, `iotlab-boot-setup` gets
  them from a DHCP request that configures nothing (busybox udhcpc,
  `iotlab-dhcp-dns`).
- Console only (`multi-user.target`, no weston), and no first boot setup
  of a flashed Jetson (`nvfb`, `nvfb-early`): every root filesystem of a
  node is new, the image is set up when it is built.
- `jetson-orin-open-linux`: as `jetson-nano-open-linux` (open node setup,
  Docker disk, persistent journal, NVIDIA packages held,
  `iotlab-gpu-test`), with the NVIDIA container toolkit
  (`nvidia-ctk runtime configure`: `docker run --runtime nvidia`).

    $ make jetson-orin-open-linux        # or jetson-orin-base, push-jetson-orin-open-linux

## Build your own image (users)

A user image is a Dockerfile based on `fitiotlab/iot-lab-open-linux-base`,
the image published by IoT-LAB. Everything needed to boot and run on the
nodes comes with it: kernels and boot files of every board, init, IoT-LAB
services and tools. There is nothing else to provide, in particular no
kernel: only the software of the experiment.

Requirements: Docker with buildx. On an x86 machine, ARM emulation to run
the commands of the Dockerfile (`RUN apt-get ...`) for the nodes platform:

    $ sudo apt install qemu-user-binfmt     # or: docker run --privileged --rm tonistiigi/binfmt --install arm,arm64
    $ docker run --rm --platform linux/arm/v7 debian:trixie uname -m    # armv7l

Dockerfile (e.g. in an empty directory):

    FROM fitiotlab/iot-lab-open-linux-base:<tag>
    RUN apt-get update && \
        apt-get install -y --no-install-recommends python3-numpy tcpdump && \
        rm -rf /var/lib/apt/lists/*
    COPY my-experiment/ /opt/my-experiment/

Build for the platform of the nodes, `linux/arm/v7` for the A8 and
Raspberry Pi 2/3/4 nodes (`linux/arm64` for the Raspberry Pi 5), and push
it to a registry the infrastructure can pull from:

    $ docker login
    $ docker buildx build --platform linux/arm/v7 -t <registry>/<user>/<image>:<tag> --push .

To try it before, load it locally and run commands in it (emulated, the
IoT-LAB services don't run in a container):

    $ docker buildx build --platform linux/arm/v7 -t my-image --load .
    $ docker run --rm --platform linux/arm/v7 my-image python3 -c "import numpy"

Rules:

- keep `/sbin/init`, the IoT-LAB services and `/home/root` of the base
  image (don't replace the init system, don't remove openssh-server).
- don't install a network manager or reconfigure `eth0`: the root
  filesystem is on NFS, the network is configured by the kernel.
- no kernel to provide or install: the nodes always boot the kernels
  deployed by IoT-LAB on the site (from `iot-lab-open-linux-base`), a
  kernel installed in the image is never booted. Its modules come with the
  base image.
- build `FROM` a recent `iot-lab-open-linux-base` tag: the infrastructure
  may refuse images based on old versions.

`fitiotlab/iot-lab-open-linux-iotlab`, the official IoT-LAB image, is built
the same way (target `open-linux-iotlab` of the Dockerfile of this
repository).

## Build the IoT-LAB images (maintainers)

Building `base` needs the A8 kernels built by iot-lab-yocto, the other
images are built on top of it. The ARM images are built with Docker buildx.
On an x86 host, the package installations of the target platform run under
emulation (qemu user mode): register the qemu binfmt handlers first, e.g.
`sudo apt install qemu-user-binfmt`. Without them the build fails with
`exec /bin/sh: exec format error`. The node tools are cross-compiled on the
build machine.

    $ make base-armhf IOTLAB_YOCTO_DIR=<iot-lab-yocto>
    $ make open-linux-iotlab-armhf IOTLAB_YOCTO_DIR=<iot-lab-yocto>
    $ make open-linux-base-arm64

`<target>-armhf` and `<target>-arm64` build one platform and load the image
in the local Docker daemon (a local tag holds one platform only).
`make push-<target>` builds both platforms and pushes the multi-platform
image (`docker login` first), with its own buildx builder
(`iot-lab-multiarch`, docker-container driver, created by `make builder`):
the default builder can't build multi-platform images.

Variables:

* `TAG`: image tag, `git describe` by default
* `IMAGE_PREFIX`: `fitiotlab/iot-lab` by default
* `IOTLAB_YOCTO_DIR`: iot-lab-yocto checkout with the A8 kernels built,
  both required: the A8 kernel
  (`build-a8/tmp/deploy/images/var-som-am35/uImage`,
  `make TARGET=a8 build-kernel`) and the A8 kernel with writable NAND
  partitions (`build-a8/tmp/deploy/images/var-som-am35-mtd-rw/uImage`,
  `make TARGET=a8 build-kernel-mtd-rw`). Without it the armhf images have no
  A8 kernel.

## License

Apache License 2.0 (`Apache-2.0`), see [LICENSE](LICENSE) and
[NOTICE](NOTICE). The license covers the files of this repository. The
images built from it contain third-party software under its own licenses:
Debian, Ubuntu and Raspberry Pi packages, and on the Jetson images the
NVIDIA Jetson Linux packages (Jetson Linux license).
