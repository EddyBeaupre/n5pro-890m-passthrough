#!/bin/bash
# Turns Secure Boot off in the EFI disk of a Proxmox VM, after a backup.
# Usage (as root on the Proxmox host): bash scripts/disable-secure-boot.sh <VMID>
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run this script as root"
[[ "${1:-}" =~ ^[0-9]+$ ]] || die "usage: $0 <VMID>"
vmid=$1

qm status "$vmid" >/dev/null 2>&1 || die "VM $vmid does not exist on this host"
[ "$(qm status "$vmid")" = "status: stopped" ] || die "VM $vmid must be shut down first"

volume=$(qm config "$vmid" --current | sed -n 's/^efidisk0: \([^,]*\).*/\1/p')
[ -n "$volume" ] || die "VM $vmid has no EFI disk"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

pvesm path "$volume" > "$work/path"
disk=$(cat "$work/path")
# LVM volumes are inactive while the VM is off
if [ ! -e "$disk" ]; then lvchange -ay -K "$disk" >/dev/null 2>&1 || true; udevadm settle; fi
[ -e "$disk" ] || die "cannot open $disk"
[ "$(qemu-img info --output=json "$disk" | python3 -c 'import json,sys; print(json.load(sys.stdin)["format"])')" = raw ] \
    || die "$disk is not in raw format: use the VM's UEFI menu instead (see docs/details.md)"

backup="/root/efidisk-$vmid-$(date +%Y%m%d-%H%M%S).raw"
dd if="$disk" of="$backup" bs=64K status=none
cmp -s "$disk" "$backup" || die "the backup does not match the disk, nothing was changed"
echo "Backup: $backup"

virt-fw-vars -i "$backup" --set-false SecureBootEnable -o "$work/new.raw" >/dev/null 2>&1 \
    || die "virt-fw-vars failed, nothing was changed"
[ "$(stat -c %s "$work/new.raw")" -le "$(stat -c %s "$backup")" ] || die "unexpected size, nothing was changed"

dd if="$work/new.raw" of="$disk" bs=64K conv=fsync,notrunc status=none
state=$(virt-fw-vars -i "$disk" --print 2>/dev/null | grep SecureBootEnable || true)
echo "$state"
grep -qiE 'off|false' <<<"$state" || die "Secure Boot still looks enabled. Restore with: dd if=$backup of=$disk bs=64K conv=fsync,notrunc"
echo "Secure Boot is off for VM $vmid."
