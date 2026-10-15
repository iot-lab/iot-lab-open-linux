# First stage U-Boot script of the IoT-LAB Jetson nodes, boot.scr.uimg at
# the root of the site TFTP server: the file the dhcp boot target of the
# U-Boot of the board loads (no SD card, no PXE configuration). The same for
# every node and image version: it loads and runs the second stage of the
# image deployed for the node, <node address>/boot.scr.
#
# This script runs from scriptaddr: the second stage is loaded elsewhere.

if tftpboot ${pxefile_addr_r} ${ipaddr}/boot.scr; then
    source ${pxefile_addr_r}
fi
echo "IoT-LAB: no boot script for ${ipaddr}, reset in 10 seconds"
sleep 10
reset
