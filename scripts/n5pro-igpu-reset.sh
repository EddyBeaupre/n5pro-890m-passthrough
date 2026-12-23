#!/bin/bash
# Proxmox hookscript for the Minisforum N5 Pro Radeon 890M iGPU:
# removes its PCI functions, then rescans the bus.
#
# Installation:
#   cp n5pro-igpu-reset.sh /var/lib/vz/snippets/
#   chmod +x /var/lib/vz/snippets/n5pro-igpu-reset.sh
#   qm set <VMID> --hookscript local:snippets/n5pro-igpu-reset.sh
#
# Requires 1002:150e and 1002:1640 to be bound to vfio-pci.
# Log: journalctl -t igpu-reset

VMID="$1"
PHASE="$2"
PCI="${PCI_ROOT:-/sys/bus/pci}"

GPU_ID="1002:150e"                 # Radeon 890M
OTHER_IDS="1002:1640"              # HDMI audio

log() { echo "igpu-reset[$VMID/$PHASE]: $*"; logger -t igpu-reset "[$VMID/$PHASE] $*" 2>/dev/null; }

dev_id() {  # sysfs path -> "vendor:device"
    local v d
    v=$(cat "$1/vendor" 2>/dev/null) || return 1
    d=$(cat "$1/device" 2>/dev/null) || return 1
    echo "${v#0x}:${d#0x}"
}

find_gpu() {  # prints the iGPU PCI address
    local p
    for p in "$PCI"/devices/*; do
        [ "$(dev_id "$p")" = "$GPU_ID" ] && { basename "$p"; return 0; }
    done
    return 1
}

driver_of() { [ -e "$1/driver" ] && basename "$(readlink -f "$1/driver")"; }

reset_igpu() {
    local gpu slot p id drv grp targets=()

    if gpu=$(find_gpu); then
        slot="${gpu%.*}"           # e.g. 0000:c7:00
        for p in "$PCI/devices/$slot".*; do
            id=$(dev_id "$p")
            case " $GPU_ID $OTHER_IDS " in *" $id "*) ;; *) continue ;; esac
            drv=$(driver_of "$p")
            # Removing a device the host is using can crash the host.
            if [ -n "$drv" ] && [ "$drv" != "vfio-pci" ]; then
                log "ERROR: $(basename "$p") ($id) is bound to '$drv' instead of vfio-pci. Nothing was changed."
                return 1
            fi
            # Never pull the iGPU out of a running VM.
            grp=$(basename "$(readlink -f "$p/iommu_group")")
            if [ -e "/dev/vfio/$grp" ] && fuser -s "/dev/vfio/$grp"; then
                log "ERROR: $(basename "$p") is in use by another VM. Nothing was changed."
                return 1
            fi
            targets+=("$p")
        done
        for p in "${targets[@]}"; do
            log "removing $(basename "$p")"
            echo 1 > "$p/remove" || { log "ERROR: removal failed"; return 1; }
        done
        sleep 2
    else
        log "iGPU not on the bus, rescan only"
    fi

    echo 1 > "$PCI/rescan" || { log "ERROR: rescan failed"; return 1; }
    sleep 2

    gpu=$(find_gpu) || { log "ERROR: iGPU not found after rescan, reboot the host"; return 1; }
    log "iGPU present: $gpu, driver: $(driver_of "$PCI/devices/$gpu")"
}

case "$PHASE" in
    pre-start)  reset_igpu || exit 1 ;;   # a failure here aborts the VM start
    post-stop)  reset_igpu ;;
    post-start|pre-stop|post-pci-prepare) ;;
    *) log "unknown phase" ;;
esac
exit 0

