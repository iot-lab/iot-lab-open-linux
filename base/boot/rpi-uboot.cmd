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

# Kernel named by DHCP (<node address>/zImage), the same file without it
if test -z "${bootfile}"; then setenv bootfile ${ipaddr}/zImage; fi
tftp ${kernel_addr_r} ${bootfile} || reset
tftp ${fdt_addr_r} ${ipaddr}/${fdtfile} || reset

# Device tree overlays of the board type: overlays= of uEnv.txt (the PoE
# HAT fan on the Raspberry Pi 4), files <node address>/overlays/<name>.dtbo.
# uEnv.txt is loaded at the unused ramdisk address: this script is running
# from scriptaddr.
if test -z "${ramdisk_addr_r}"; then setenv ramdisk_addr_r 0x02700000; fi
if test -z "${overlay_addr_r}"; then setenv overlay_addr_r 0x03000000; fi
setenv overlays
tftp ${ramdisk_addr_r} ${ipaddr}/uEnv.txt || reset
env import -t ${ramdisk_addr_r} ${filesize}
fdt addr ${fdt_addr_r}
fdt resize 0x10000
for overlay in ${overlays}; do
    tftp ${overlay_addr_r} ${ipaddr}/overlays/${overlay}.dtbo || reset
    fdt apply ${overlay_addr_r} || reset
done

# The root filesystem is the read-only NFS export of the image, /sbin/init
# of the image stacks a RAM overlay on top of it.
setenv bootargs "root=/dev/nfs nfsroot=${rootpath},tcp ro rootwait ip=dhcp 8250.nr_uarts=1 console=ttyS0,115200 smsc95xx.macaddr=${ethaddr} lan78xx.macaddr=${ethaddr} net.ifnames=0 panic=15"
bootz ${kernel_addr_r} - ${fdt_addr_r} || reset
