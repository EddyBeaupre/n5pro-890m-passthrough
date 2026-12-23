# Windows 11 with the Radeon 890M on a Minisforum N5 Pro, from zero

This guide takes a **Minisforum N5 Pro** from an empty system disk to a **Windows 11 virtual machine that uses the built-in Radeon 890M graphics**, with the picture on the HDMI port. Proxmox VE runs underneath, so the same box can still host other VMs and containers.

You do not need to know Proxmox or Linux. Follow the steps in order and do not skip the **Checkpoint** at the end of each one.

**Already have Proxmox installed?** Start at [step 1](#step-1--set-up-the-bios), then go to [step 3](#step-3--reserve-the-graphics-for-the-vm).

## Is this guide for you?

| | |
|---|---|
| ✅ Minisforum **N5 Pro** (Ryzen AI 9 HX PRO 370, Radeon **890M**) | This is the machine it was written on |
| ❌ Minisforum **N5** (non-Pro) and other models | They have a different graphics chip. The IDs and files used here will not work |

Good to know before you start:

- **The N5 Pro's own screen output will belong to Windows.** You will manage Proxmox from a web browser on another computer.
- **Only one running VM at a time** can use the graphics.
- **It was validated on one machine.** Yours may behave differently, so keep backups. [What exactly was tested](docs/details.md#what-was-tested).

## The steps

| Step | What you do | Where |
|---|---|---|
| [1](#step-1--set-up-the-bios) | Set up the BIOS | N5 Pro |
| [2](#step-2--install-proxmox) | Install Proxmox | N5 Pro, then browser |
| [3](#step-3--reserve-the-graphics-for-the-vm) | Reserve the graphics for the VM | Proxmox shell |
| [4](#step-4--create-the-two-rom-files) | Create the two ROM files | Proxmox shell |
| [5](#step-5--create-the-vm-and-install-windows-11) | Create the VM and install Windows 11 | Browser |
| [6](#step-6--turn-off-secure-boot-in-the-vm) | Turn off Secure Boot in the VM | Windows, then Proxmox shell |
| [7](#step-7--give-the-graphics-to-windows) | Give the graphics to Windows | Proxmox shell |
| [8](#step-8--prevent-code-43-on-the-next-start) | Prevent Code 43 on the next start | Windows |
| [9](#step-9--final-test) | Final test | Browser |

Then: [Everyday rules](#everyday-rules) · [If something goes wrong](#if-something-goes-wrong) · [Undo everything](#undo-everything)

## What you need

- The N5 Pro, with a **network cable** plugged in
- A **screen and USB keyboard** for steps 1 and 2
- A **USB stick** (its contents will be erased)
- **Another computer** on the same network
- These downloads:

| Download | From |
|---|---|
| Proxmox VE ISO installer | [proxmox.com/en/downloads](https://www.proxmox.com/en/downloads) |
| Windows 11 ISO (x64) | [microsoft.com/software-download/windows11](https://www.microsoft.com/software-download/windows11) |
| VirtIO drivers for Windows | [virtio-win.iso](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso) |
| N5 Pro BIOS package | [Minisforum support](https://www.minisforum.com/pages/product-info) |

The BIOS package is only a source for one file. **You do not have to update your BIOS.**

### Five words you will see

| Word | Meaning |
|---|---|
| **Host** | The N5 Pro itself, running Proxmox |
| **VM** | A virtual machine: here, your Windows 11 |
| **Passthrough** | Lending a real piece of hardware to a VM |
| **ROM** | A small file the graphics chip needs to start inside the VM |
| **Code 43** | The Windows error meaning "this device failed to start". This guide exists to avoid it |

---

## Step 1 · Set up the BIOS

1. Connect the screen and keyboard, turn on the N5 Pro, and tap **Del** repeatedly to enter the BIOS.
2. Find these settings and set them:

   | Setting | Value |
   |---|---|
   | **SVM** (AMD virtualization) | Enabled |
   | **IOMMU** | Enabled |
   | **Secure Boot** | Disabled |

3. Save and exit.

The names and menus vary with the BIOS version. SVM and IOMMU are usually under *Advanced*, in the CPU and AMD CBS menus. If you cannot find one, continue: step 3 tells you whether both are active.

> Once Proxmox is installed, you can also get back to the BIOS by running `systemctl reboot --firmware-setup`.

## Step 2 · Install Proxmox

> ⚠️ **The disk you choose in the installer is completely erased**, including any system already on it. If the N5 Pro contains disks with data, unplug them first.

### Prepare the USB stick

On your other computer, write the Proxmox ISO to the stick with [balenaEtcher](https://etcher.balena.io) (Windows, macOS, Linux) or [Rufus](https://rufus.ie/en/) (Windows, choose **DD image** mode if asked).

### Run the installer

1. Plug the stick into the N5 Pro, turn it on, and choose the stick in the boot menu or in the BIOS boot order.
2. Choose **Install Proxmox VE (Graphical)**.
3. **Target disk:** pick the disk for Proxmox and keep the default file system, **ext4**. This guide assumes that choice.
4. Set your country, time zone, and a **strong password**. The user name will be `root`.
5. **Network:** check that the interface shown is the port your cable uses, and choose an IP address that nothing else on your network uses. **Write it down.**
6. Let it install, then remove the stick when it restarts.

### Open Proxmox from your other computer

1. In a browser, go to `https://YOUR-IP:8006` (with the address you wrote down).
2. The browser warns about the certificate. This is expected on a new installation: continue.
3. Log in as `root`, with *Linux PAM standard authentication*. Close the subscription message.

### Turn on the free updates

1. In the left column, click your server's name, then **Updates > Repositories**.
2. Select each line whose component contains `enterprise` and click **Disable**.
3. Click **Add**, choose **No-Subscription**, then **Add**.
4. Go to **Updates**, click **Refresh**, wait for it to finish, then click **Upgrade**. Answer `y` in the window that opens.
5. Click **Reboot** at the top right.

**✔ Checkpoint:** after the restart, you can log in from your other computer. From now on, the N5 Pro's screen is not needed.

## Step 3 · Reserve the graphics for the VM

By default, Proxmox takes the graphics chip for itself. Here you tell it to leave the chip alone.

**How to type commands:** click your server's name in the left column, then **Shell**. Paste each block and press Enter.

### 3.1 Get this repository

At the top of this GitHub page, click **Code** and copy the HTTPS address. Then, using that address:

```bash
apt update && apt install -y git unzip
git clone PASTE-THE-ADDRESS-HERE /root/n5pro
cd /root/n5pro
```

> All the following commands run from this folder. If you open a new shell, type `cd /root/n5pro` first.

### 3.2 Add a boot option

```bash
cp /etc/default/grub /root/grub.bak
nano /etc/default/grub
```

`nano` is a text editor. With the arrow keys, go to the line that starts with `GRUB_CMDLINE_LINUX_DEFAULT` and make it read:

```
GRUB_CMDLINE_LINUX_DEFAULT="quiet iommu=pt"
```

Save with **Ctrl+O** then **Enter**, and quit with **Ctrl+X**. Then apply:

```bash
update-grub
```

> **Installed Proxmox on ZFS instead of ext4?** Your machine may not use GRUB. See [Boot loader](docs/details.md#boot-loader).

### 3.3 Reserve the two devices

```bash
cat examples/host/initramfs-modules >> /etc/initramfs-tools/modules
cp examples/host/vfio.conf /etc/modprobe.d/vfio.conf
update-initramfs -u -k all
reboot
```

The first two lines tell Proxmox to hand the graphics and its HDMI sound to `vfio-pci`, the driver that lends devices to VMs. The screen connected to the N5 Pro stops being useful after this restart. That is normal.

**✔ Checkpoint:** wait for the restart, open the **Shell** again, then:

```bash
cd /root/n5pro
bash scripts/check-host.sh
```

Every line under **Step 1** and **Step 3** must say `[ OK ]`. The `[TODO]` lines are for later steps. If a line says `[FAIL]`, see [If something goes wrong](#if-something-goes-wrong) before going further.

## Step 4 · Create the two ROM files

The graphics chip needs two files to start inside a VM. They belong to AMD and Minisforum, so they cannot be shared here, but you can make them from your own machine and its BIOS package.

### 4.1 First file: the video BIOS

```bash
python3 scripts/extract-vbios.py /usr/share/kvm/vbios_890m.bin
```

You should see `Written: /usr/share/kvm/vbios_890m.bin`.

### 4.2 Second file: the display driver (GOP)

1. Check your board name:

   ```bash
   dmidecode -s baseboard-product-name
   ```

   The tested machine answers `F8NAB`. Your BIOS package must be for the same board.

2. On your other computer, unzip the BIOS package and find the large `.BIN` file (32 MB), named `F8NAB.BIN` here.

3. Send it to Proxmox. On Windows, open **PowerShell** in the folder that contains the file. On macOS or Linux, open a terminal there. Then, with your own IP address:

   ```
   scp F8NAB.BIN root@YOUR-IP:/root/
   ```

   Answer `yes` if asked, then type your Proxmox password.

4. Back in the Proxmox **Shell**, download the extraction tool, then build the file:

   ```bash
   mkdir -p /root/gop && cd /root/gop
   wget https://github.com/LongSoft/UEFITool/releases/download/0.40.0/UEFIExtract_0.40.0_x64_linux.zip
   unzip UEFIExtract_0.40.0_x64_linux.zip
   mv /root/F8NAB.BIN .
   ./uefiextract F8NAB.BIN all
   cd /root/n5pro
   python3 scripts/build-gop-rom.py /root/gop/F8NAB.BIN.dump /usr/share/kvm/AMDGopDriver_890m.rom
   ```

With BIOS package 1.04, the result is:

```
Driver: AMD GOP X64 Rel Driver Rev.3.10.9.Mar  2 2025.23:12:34
sha256: c65ce9596f36f75dfc6585fea2d0a9c17ba0cd7c9d373e570923a60e80e69241
```

Another BIOS version can give a different result.

> **Do not use an `AMDGopDriver.rom` found online.** The generic one tried here dated from 2022, before the 890M existed.

**✔ Checkpoint:** run `bash scripts/check-host.sh` again. Both **Step 4** lines must say `[ OK ]`. Copy the two files from `/usr/share/kvm/` to another computer: the VM will not start without them.

## Step 5 · Create the VM and install Windows 11

Windows is installed **without** the 890M first. You will see it through the browser.

### 5.1 Send the two ISO files to Proxmox

In the left column, open your server, click **local**, then **ISO Images > Upload**. Upload the Windows ISO, then `virtio-win.iso`.

### 5.2 Create the VM

Click **Create VM** at the top right. Leave everything not listed here at its default value.

| Tab | Setting |
|---|---|
| **General** | VM ID: `100`. Name: `windows11` |
| **OS** | ISO image: your Windows ISO. Type: **Microsoft Windows**. Version: **11/2022/2025**. Tick **Add additional drive for VirtIO drivers** and choose `virtio-win.iso` |
| **System** | Machine: **q35**. BIOS: **OVMF (UEFI)**. EFI Storage and TPM Storage: **local-lvm**. TPM version: **v2.0**. SCSI Controller: **VirtIO SCSI single**. Tick **Qemu Agent**. Leave **Pre-Enroll keys** ticked |
| **Disks** | Bus: **SCSI**. Storage: **local-lvm**. Size: `128` or more. Tick **Discard** |
| **CPU** | Cores: `8`. Type: **host** |
| **Memory** | `8192` or more. **This memory is fully reserved while the VM runs**: leave at least 4 GB for Proxmox |
| **Network** | Model: **VirtIO (paravirtualized)** |

If your VM ID is not `100`, replace `100` in all the commands that follow.

### 5.3 Install Windows

1. Select the VM in the left column, open **Console**, and click **Start**. Press a key when asked to boot from the CD.
2. Follow the installer until it asks where to install Windows. **The list is empty: this is normal**, Windows does not know the virtual disk yet.
3. Click **Load driver**, browse to the VirtIO CD, and choose `vioscsi\w11\amd64`. The disk appears.
4. Load the network driver the same way: `NetKVM\w11\amd64`. Without it, Windows setup has no internet access later.
5. Select the disk and finish the installation.

### 5.4 Install the VirtIO tools

In Windows, open the VirtIO CD in File Explorer and run **`virtio-win-guest-tools.exe`**. Then restart Windows and install its updates.

**✔ Checkpoint:** in Proxmox, the VM's **Summary** page shows an IP address. This means Windows and Proxmox can talk to each other.

> **Make a backup now:** select the VM, then **Backup > Backup now**. If something goes wrong later, you can come back here.

## Step 6 · Turn off Secure Boot in the VM

The file made in step 4.2 is not signed, so Secure Boot would block it. This only concerns the VM.

### 6.1 Check BitLocker first

Windows 11 can encrypt its disk without telling you. Changing Secure Boot may then make it ask for a recovery key.

In Windows, right-click the **Start** button, choose **Terminal (Admin)**, and type:

```powershell
manage-bde -status C:
```

Look at **Protection Status**:

- **Protection Off:** nothing to do.
- **Protection On:** show your recovery key, **write it down**, then pause the protection:

  ```powershell
  manage-bde -protectors -get C:
  manage-bde -protectors -disable C: -RebootCount 0
  ```

### 6.2 Turn it off

1. Shut down Windows from its Start menu, and wait until Proxmox shows the VM as stopped.
2. In the Proxmox **Shell**:

   ```bash
   cd /root/n5pro
   bash scripts/disable-secure-boot.sh 100
   ```

The script saves a backup before it changes anything.

**✔ Checkpoint:** the last line says `Secure Boot is off for VM 100`. Start the VM to check that Windows still opens, then shut it down again.

## Step 7 · Give the graphics to Windows

### 7.1 Install the helper script

Proxmox runs this script every time the VM starts or stops. It gives the graphics chip a clean restart and prevents two VMs from using it at once.

1. In the browser, go to **Datacenter > Storage**, select **local**, click **Edit**, and add **Snippets** to the **Content** list. Keep the others selected.
2. In the **Shell**:

   ```bash
   mkdir -p /var/lib/vz/snippets
   cp scripts/n5pro-igpu-reset.sh /var/lib/vz/snippets/
   chmod +x /var/lib/vz/snippets/n5pro-igpu-reset.sh
   ```

### 7.2 Attach the 890M

With the VM **shut down**:

```bash
VMID=100
GPU=$(lspci -Dn -d 1002:150e | awk 'NR==1{print $1}')
AUDIO=${GPU%.*}.1
echo "Graphics: $GPU   Sound: $AUDIO"
```

The answer must show two addresses, such as `0000:c7:00.0` and `0000:c7:00.1`. The numbers can differ on your machine. Then:

```bash
qm set $VMID --hostpci0 $GPU,pcie=1,romfile=vbios_890m.bin
qm set $VMID --hostpci1 $AUDIO,pcie=1,romfile=AMDGopDriver_890m.rom
qm set $VMID --hookscript local:snippets/n5pro-igpu-reset.sh
```

### 7.3 First start

1. Connect a screen to the N5 Pro's **HDMI** port.
2. Start the VM. The browser **Console** still works, so use it if the HDMI screen stays black.
3. In Windows, right-click **Start** and open **Device Manager > Display adapters**. If there is no **AMD Radeon 890M**, install the driver from [AMD's site](https://www.amd.com/en/support/download/drivers.html) and restart Windows.

**✔ Checkpoint:** Device Manager shows **AMD Radeon(TM) 890M Graphics** without a yellow warning sign, and the picture appears on the HDMI screen.

A second adapter, *Microsoft Basic Display Adapter*, is also listed. It is the browser console: keep it, it is your safety net.

> **Do not stop here.** Without step 8, Code 43 comes back the next time you start the VM.

## Step 8 · Prevent Code 43 on the next start

When Windows shuts down, it leaves the graphics chip in a state it cannot restart from. The solution is to have Windows switch the 890M off just before shutting down, and back on at startup.

1. In Windows, open this GitHub page and click **Code > Download ZIP**. Right-click the file, choose **Extract All**, and open the `windows` folder.
2. Right-click an empty area of that folder and choose **Open in Terminal**. Type this to get administrator rights:

   ```powershell
   Start-Process powershell -Verb RunAs -ArgumentList "-NoExit","-ExecutionPolicy Bypass","-File `"$PWD\install-igpu-reset.ps1`""
   ```

3. Accept the prompt.

**✔ Checkpoint:** the new window ends with `Done`, and `disable.cmd` is listed just above it.

If the script stops with `scripts.ini already exists`, or if you have Windows 11 **Home**, see [Automation by hand](docs/details.md#automation-by-hand).

## Step 9 · Final test

Do these three tests in order. Each time, check that the picture comes back and that Device Manager shows no error.

| # | Test |
|---|---|
| 1 | Restart from the Windows Start menu |
| 2 | Shut down from the Windows Start menu, then **Start** in Proxmox |
| 3 | **Shutdown** in Proxmox, then **Start** |

The HDMI screen can stay black for a while during startup, until Windows switches the 890M back on.

To see what happened, in Windows:

```powershell
Get-Content C:\Windows\Temp\igpu-reset.log
```

Each `disable` and `enable` must be followed by `code 0`.

**🎉 All three tests pass? You are done.** Three finishing touches:

- **BitLocker:** if you paused it in step 6, run `manage-bde -protectors -enable C:`.
- **Keyboard and mouse:** to use them directly on the N5 Pro, plug them in, then in Proxmox select the VM and use **Hardware > Add > USB Device > Use USB Vendor/Device ID**.
- **Automatic start:** in the VM's **Options**, set **Start at boot** to *Yes*.

---

## Everyday rules

- **Use Shutdown, never Stop.** *Stop* is like pulling the power cord: Windows cannot switch the 890M off, and Code 43 may return. If it happens, shut down the VM and **reboot the N5 Pro**.
- **After a BIOS update,** redo step 4, then run `check-host.sh`.
- **After adding or removing hardware,** redo step 7.2: the addresses may have changed.
- **After a Proxmox update,** run `check-host.sh` if the graphics stop working.

## If something goes wrong

Start with `bash scripts/check-host.sh` in the Proxmox shell. It points to the step to redo.

| What you see | What to do |
|---|---|
| **SVM is off** or **IOMMU is off** | Go back to step 1 |
| **iommu=pt is not active** | Redo step 3.2, then reboot. On ZFS, see [Boot loader](docs/details.md#boot-loader) |
| **uses driver 'amdgpu'** (or `snd_hda_intel`) | Redo step 3.3 and reboot. Still there? See [If the host keeps the graphics](docs/details.md#if-the-host-keeps-the-graphics) |
| **Code 43 the first time** | Reboot the N5 Pro, then check steps 4 and 6 |
| **Code 43 after a shutdown** | Reboot the N5 Pro, then check step 8 and its log |
| **HDMI is black but Windows runs** | Wait a little, then look in Device Manager through the browser **Console** |
| **The VM does not start** | Read the error in the task list at the bottom of the page. The messages are explained [here](docs/details.md#hookscript-messages) |
| **Windows asks for a BitLocker key** | Enter the key you wrote down in step 6 |
| **Proxmox is unreachable after step 3** | Connect a screen and keyboard and restart. In the boot menu, press `e`, add ` module_blacklist=vfio_pci` at the end of the line that starts with `linux`, and press **Ctrl+X**. The screen should then work for this one start, so you can check the network and your changes (not tested) |

## Undo everything

These steps were not tested.

1. **VM**, shut down: `qm set 100 --delete hostpci0,hostpci1,hookscript`
2. **Windows:** delete the `iGPU-Enable` task in Task Scheduler. In `gpedit.msc`, remove the script under *Computer Configuration > Windows Settings > Scripts > Shutdown*. Then delete `C:\Program Files\iGPU-Reset`.
3. **Host:**

   ```bash
   cp /root/grub.bak /etc/default/grub
   rm /etc/modprobe.d/vfio.conf
   nano /etc/initramfs-tools/modules      # remove the three vfio lines
   update-grub
   update-initramfs -u -k all
   reboot
   ```

## Going further

[docs/details.md](docs/details.md) explains why each step exists, what was tested, and the options for ZFS, other boot loaders and special cases.

| File | Purpose |
|---|---|
| `scripts/check-host.sh` | Checks your progress, changes nothing |
| `scripts/extract-vbios.py` | Step 4.1 |
| `scripts/build-gop-rom.py` | Step 4.2 |
| `scripts/disable-secure-boot.sh` | Step 6 |
| `scripts/n5pro-igpu-reset.sh` | Step 7, run by Proxmox |
| `windows/install-igpu-reset.ps1` | Step 8 |
| `examples/` | Host settings and a reference VM configuration |

## Credits and license

Built on the work of [isc30/ryzen-gpu-passthrough-proxmox](https://github.com/isc30/ryzen-gpu-passthrough-proxmox), [its issue #131](https://github.com/isc30/ryzen-gpu-passthrough-proxmox/issues/131) for the `pnputil` idea, the [Proxmox forum](https://forum.proxmox.com/posts/807349/), and [LongSoft/UEFITool](https://github.com/LongSoft/UEFITool).

[MIT License](LICENSE). Provided without warranty.
