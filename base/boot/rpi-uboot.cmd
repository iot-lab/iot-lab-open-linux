# Second stage U-Boot script of the IoT-LAB Raspberry Pi 2/3/4 gateways.
#
# The first stage script of the SD card gets the address of the node from
# DHCP and loads this script from <node address>/boot.scr: on the site TFTP
# server, <node address> points to the boot files of the root filesystem
# image deployed for the node (kernel, device trees, overlays, uEnv.txt and
# this script).
#
# bootfile comes from the DHCP filename option, fdtfile is set by the
# Raspberry Pi U-Boot from the board revision, rootpath comes from the DHCP
# root-path option (NFS root of the node).

# U-Boot names the device tree after mainline Linux, the image ships the
# Raspberry Pi kernel ones (same name on the Raspberry Pi 4)
if test "${fdtfile}" = "bcm2836-rpi-2-b.dtb"; then setenv fdtfile bcm2709-rpi-2-b.dtb; fi
if test "${fdtfile}" = "bcm2837-rpi-3-b.dtb"; then setenv fdtfile bcm2710-rpi-3-b.dtb; fi
if test "${fdtfile}" = "bcm2837-rpi-3-b-plus.dtb"; then setenv fdtfile bcm2710-rpi-3-b-plus.dtb; fi

# Serial console of the GPIO header: the PL011 UART on the Raspberry Pi 2,
# the mini UART on the Raspberry Pi 3 and 4 (the PL011 drives Bluetooth)
setenv console ttyS0
if test "${fdtfile}" = "bcm2709-rpi-2-b.dtb"; then setenv console ttyAMA0; fi

# Kernel named by DHCP (<node address>/zImage), the same file without it
if test -z "${bootfile}"; then setenv bootfile ${ipaddr}/zImage; fi
tftp ${kernel_addr_r} ${bootfile} || reset
tftp ${fdt_addr_r} ${ipaddr}/${fdtfile} || reset

# Device tree overlays of the board type: overlays= of uEnv.txt (the PoE
# HAT fan on the Raspberry Pi 4), files <node address>/overlays/<name>.dtbo.
# uEnv.txt is loaded at the unused ramdisk address: this script is running
# from scriptaddr.
#
# An overlay is optional: one that can't be loaded or applied is skipped,
# the node boots without it instead of resetting in a loop. A failed fdt
# apply leaves the device tree invalid (libfdt), so the device tree is
# loaded again, without the overlays applied before. The libfdt of U-Boot
# 2025.01 fails on rpi-poe (FDT_ERR_NOTFOUND: the phandle of the target
# node replaced by the one of the overlay).
if test -z "${ramdisk_addr_r}"; then setenv ramdisk_addr_r 0x02700000; fi
if test -z "${overlay_addr_r}"; then setenv overlay_addr_r 0x03000000; fi
setenv overlays
tftp ${ramdisk_addr_r} ${ipaddr}/uEnv.txt || reset
env import -t ${ramdisk_addr_r} ${filesize}
fdt addr ${fdt_addr_r}
fdt resize 0x10000
for overlay in ${overlays}; do
    if tftp ${overlay_addr_r} ${ipaddr}/overlays/${overlay}.dtbo && fdt apply ${overlay_addr_r}; then
        echo "Overlay ${overlay} applied"
    else
        echo "Overlay ${overlay} skipped: device tree loaded again without the overlays"
        tftp ${fdt_addr_r} ${ipaddr}/${fdtfile} || reset
        fdt addr ${fdt_addr_r}
        fdt resize 0x10000
    fi
done

# The root filesystem is the read-only NFS export of the image, /sbin/init
# of the image stacks a RAM overlay on top of it.
setenv bootargs "root=/dev/nfs nfsroot=${rootpath},tcp ro rootwait ip=dhcp 8250.nr_uarts=1 console=${console},115200 smsc95xx.macaddr=${ethaddr} lan78xx.macaddr=${ethaddr} net.ifnames=0 panic=15"
bootz ${kernel_addr_r} - ${fdt_addr_r} || reset
