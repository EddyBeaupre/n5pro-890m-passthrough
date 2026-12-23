# Technical details

You do not need this page to follow the [guide](../README.md). It explains the choices and covers special cases.

- [Why it works](#why-it-works)
- [What was tested](#what-was-tested)
- [Boot loader](#boot-loader)
- [Boot options you do not need](#boot-options-you-do-not-need)
- [If the host keeps the graphics](#if-the-host-keeps-the-graphics)
- [The GOP driver](#the-gop-driver)
- [Secure Boot from the UEFI menu](#secure-boot-from-the-uefi-menu)
- [Hookscript messages](#hookscript-messages)
- [Automation by hand](#automation-by-hand)
- [Create the VM from the command line](#create-the-vm-from-the-command-line)

## Why it works

Four things were in place when passthrough worked:

1. The machine's own **VBIOS** is given to the video function (`.0`).
2. The **GOP driver taken from the board's BIOS** is given to the audio function (`.1`).
3. **Secure Boot is off in the VM**, because the GOP ROM is not signed.
4. **Windows disables the iGPU before it shuts down.** The only reset the chip offers (`pm`) is not enough: the hardware keeps the state left by the Windows driver.

Items 1 to 3 were combined before the first successful start and were not tested separately. Item 4 was verified on its own: without it, Code 43 came back on the second start.

## What was tested

| Item | Version |
|---|---|
| Machine | Minisforum N5 Pro, `F8NAB` board, Ryzen AI 9 HX PRO 370 |
| Installed BIOS | 1.01 |
| BIOS the GOP was taken from | 1.04 (`F8NAB.BIN`) |
| Proxmox VE | 9.3.1, kernels 7.0.14-35 and 7.0.14-36, UEFI boot with GRUB |
| QEMU / OVMF | 11.1.3-4 / 4.2026.08-1 |
| Windows | 11 Enterprise Insider, build 26340 |
| AMD driver | 32.0.21030.2001 |

| PCI function | ID | Role |
|---|---|---|
| `c7:00.0` | `1002:150e` | Radeon 890M |
| `c7:00.1` | `1002:1640` | HDMI/DP audio |

**Verified on this machine:** the host settings, both ROM files, the hookscript, the Secure Boot script (on ZFS and LVM test VMs), and the three shutdown and restart tests of step 9.

**Not replayed from a blank machine:** the Proxmox and Windows installations (steps 2 and 5) follow the standard procedure. `install-igpu-reset.ps1` repeats changes that were made and tested by hand in the VM, but the script itself has not been run from start to finish. USB passthrough, Windows 11 Home and "Undo everything" were not tested.

## Boot loader

The guide assumes GRUB. To find out what your machine uses:

```bash
efibootmgr -v | grep -i -E 'proxmox|boot manager'
```

| Result contains | Boot loader | File to edit |
|---|---|---|
| `shimx64.efi` or `grubx64.efi` | GRUB (tested) | `/etc/default/grub` |
| `systemd-bootx64.efi` | systemd-boot, common with ZFS (not tested) | `/etc/kernel/cmdline` |

With systemd-boot, replace step 3.2 with this: add `iommu=pt` at the end of the **single line** in `/etc/kernel/cmdline`, then run:

```bash
proxmox-boot-tool refresh
```

## Boot options you do not need

| Option | Why not |
|---|---|
| `amd_iommu=on` | The AMD IOMMU is already on by default |
| `initcall_blacklist=sysfb_init` | Used in other guides to keep the boot screen off the GPU. Not needed here |
| `video=efifb:off` | Same purpose, in older guides |
| `pcie_acs_override=...` | The devices are already isolated from each other, and it weakens that isolation |

`cpu: host,hidden=1` and binding `1022:15e3` to `vfio-pci` were not needed either. Older guides also load `vfio_virqfd`, a module that no longer exists: it is now part of `vfio`.

## If the host keeps the graphics

No driver had to be blacklisted on the tested machine. The modules listed in `/etc/initramfs-tools/modules` load early enough for `vfio-pci` to win. Listing them only in `/etc/modules` loads them later, which may be too late.

`Kernel modules: amdgpu` in the output of `lspci -nnk` is normal. Only `Kernel driver in use` matters.

If `amdgpu` or `snd_hda_intel` still owns a device, try these in order. They were not tested here.

1. Add to `/etc/modprobe.d/vfio.conf`:

   ```
   softdep amdgpu pre: vfio-pci
   softdep snd_hda_intel pre: vfio-pci
   ```

2. Still not enough? Create `/etc/modprobe.d/blacklist-amdgpu.conf`:

   ```
   blacklist amdgpu
   ```

   The host can then no longer use any AMD graphics card, including an external one.

After each attempt, run `update-initramfs -u -k all` and reboot.

Do not blacklist `snd_hda_intel`: it also drives the host's other sound devices. Do not add the other `c7:00.x` functions, such as the USB controller, to `vfio.conf`.

## The GOP driver

In UEFITool, the module named `AmdGopDriver` is the **32-bit** version and does not work. The 64-bit driver has no name: it is in module `A0327FE0-1FDA-4E5B-905D-B510C45A61D0`. `build-gop-rom.py` finds it by its content and wraps it in a PCI option ROM.

If the script reports `0 x64 GOP driver(s) found`, check that `uefiextract` created the `.dump` folder and that the BIOS package is for your board.

## Secure Boot from the UEFI menu

An alternative to `disable-secure-boot.sh`, useful if the VM's disks are in `qcow2` format (not tested here): start the VM, press **Esc** in the console, then open **Device Manager > Secure Boot Configuration** and clear **Attempt Secure Boot**.

To restore a backup made by the script, with the VM shut down:

```bash
VMID=100
EFI=$(pvesm path "$(qm config $VMID | sed -n 's/^efidisk0: \([^,]*\).*/\1/p')")
echo "$EFI"      # check it before you continue: dd overwrites its target
dd if=/root/efidisk-YOUR-BACKUP.raw of="$EFI" bs=64K conv=fsync,notrunc
```

On LVM, first run `lvchange -ay -K "$EFI"`.

## Hookscript messages

Read them on the host with `journalctl -b -t igpu-reset`.

| Message | Meaning |
|---|---|
| `is bound to '...' instead of vfio-pci` | The host still uses the graphics: redo step 3 |
| `is in use by another VM` | Shut down the other VM first |
| `iGPU not found after rescan` | Reboot the host |

Proxmox runs the hookscript **before** its own "device in use" check. Without the script's guard, starting a second VM would pull the iGPU out of the first one.

## Automation by hand

Use this if `install-igpu-reset.ps1` cannot run. The script never overwrites existing local policy scripts.

1. Create the folder `C:\Program Files\iGPU-Reset` with two files.

   `disable.cmd`:

   ```bat
   @echo off
   pnputil /disable-device /deviceid "PCI\VEN_1002&DEV_150E"
   exit /b 0
   ```

   `enable.cmd`:

   ```bat
   @echo off
   pnputil /enable-device /deviceid "PCI\VEN_1002&DEV_150E"
   exit /b 0
   ```

2. In an administrator terminal, turn off Fast Startup: `powercfg /h off`
3. In **Task Scheduler**, create a task that runs `enable.cmd` **at startup**, as user **SYSTEM**, with the highest privileges.
4. In `gpedit.msc`, open **Computer Configuration > Windows Settings > Scripts > Shutdown** and add `disable.cmd`.

**Windows 11 Home** has no `gpedit.msc` and was not tested. The manual way is to run `disable.cmd` as administrator just before each shutdown. The HDMI screen goes black at that moment.

## Create the VM from the command line

Equivalent to step 5.2. Adapt the storage and the ISO names:

```bash
VMID=100
STORAGE=local-lvm
qm create $VMID --name windows11 --ostype win11 --machine q35 --bios ovmf \
  --cpu host --cores 8 --memory 8192 --agent 1 --scsihw virtio-scsi-single \
  --efidisk0 $STORAGE:1,efitype=4m,pre-enrolled-keys=1 \
  --tpmstate0 $STORAGE:1,version=v2.0 \
  --scsi0 $STORAGE:128,discard=on,iothread=1,ssd=1 \
  --net0 virtio,bridge=vmbr0 \
  --ide2 local:iso/YOUR-WINDOWS.iso,media=cdrom \
  --ide0 local:iso/virtio-win.iso,media=cdrom \
  --boot 'order=ide2;scsi0'
```

After installing Windows, run `qm set $VMID --boot order=scsi0`.
