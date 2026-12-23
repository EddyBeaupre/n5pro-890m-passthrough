#!/bin/bash
# Checks each host-side step of the guide. Read-only: it changes nothing.
# Usage (as root on the Proxmox host): bash scripts/check-host.sh

GPU_ID="1002:150e"
AUDIO_ID="1002:1640"
bad=0

ok()   { echo "  [ OK ] $*"; }
fail() { echo "  [FAIL] $*"; bad=1; }
todo() { echo "  [TODO] $*"; }

[ "$(id -u)" = 0 ] || { echo "Run this script as root."; exit 1; }

echo "Step 1 - BIOS"
if grep -qw svm /proc/cpuinfo; then ok "CPU virtualization (SVM) is on"; else fail "SVM is off: enable it in the BIOS"; fi
if [ -n "$(ls -A /sys/kernel/iommu_groups 2>/dev/null)" ]; then ok "IOMMU is on"; else fail "IOMMU is off: enable it in the BIOS"; fi

gpu=$(lspci -Dn -d "$GPU_ID" | awk 'NR==1{print $1}')
if [ -z "$gpu" ]; then
    fail "No Radeon 890M ($GPU_ID) found. This guide is only for the N5 PRO."
    exit 1
fi
audio=""
for a in $(lspci -Dn -d "$AUDIO_ID" | awk '{print $1}'); do
    [ "${a%.*}" = "${gpu%.*}" ] && audio=$a
done
ok "Radeon 890M found at $gpu"
if [ -n "$audio" ]; then ok "HDMI audio found at $audio"; else fail "HDMI audio ($AUDIO_ID) not found next to the iGPU"; fi

echo "Step 3 - Host settings"
if grep -qw 'iommu=pt' /proc/cmdline; then ok "iommu=pt is active"; else fail "iommu=pt is not active: edit the boot options, then reboot"; fi
if lsinitramfs "/boot/initrd.img-$(uname -r)" 2>/dev/null | grep -q 'modprobe.d/vfio.conf'; then
    ok "vfio.conf is in the initramfs"
else
    fail "vfio.conf is not in the initramfs: run update-initramfs -u -k all, then reboot"
fi
for dev in $gpu $audio; do
    drv=none
    [ -e "/sys/bus/pci/devices/$dev/driver" ] && drv=$(basename "$(readlink -f "/sys/bus/pci/devices/$dev/driver")")
    if [ "$drv" = vfio-pci ]; then ok "$dev is reserved (vfio-pci)"; else fail "$dev uses driver '$drv' instead of vfio-pci"; fi
done

echo "Step 4 - ROM files"
for rom in vbios_890m.bin AMDGopDriver_890m.rom; do
    f="/usr/share/kvm/$rom"
    if [ ! -e "$f" ]; then
        todo "$f does not exist yet"
    elif [ "$(head -c 2 "$f" | od -An -tx1 | tr -d ' \n')" = 55aa ]; then
        ok "$f looks valid"
    else
        fail "$f is not a valid ROM"
    fi
done

echo "Step 7 - Hookscript"
hook=/var/lib/vz/snippets/n5pro-igpu-reset.sh
if [ ! -e "$hook" ]; then todo "$hook is not installed yet"
elif [ -x "$hook" ]; then ok "$hook is installed"
else fail "$hook is not executable: chmod +x $hook"; fi

echo
if [ "$bad" = 0 ]; then echo "No problem found."; else echo "Fix the [FAIL] lines before you continue."; fi
exit "$bad"
