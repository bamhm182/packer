# Windows (libvirt)

Base installs of Windows 7 SP1, 8.1, 10 22H2, 11 and Server 2025, built with QEMU/KVM from an `autounattend.xml` on a virtual floppy, then provisioned over SSH (WinRM on Windows 7) with the scripts in `<release>/scripts/`.

```sh
cd 10/22h2/base && packer init . && packer build .
```

The `Administrator` password is `Packer-Default-1` unless you set `-var privileged_password=...`. It is a well-known default: change it, or rotate it after first boot.

## Install media

Neither the Windows ISOs nor the VirtIO drivers ISO can be downloaded unattended, so Packer looks for them on disk and fails if they are missing. For each file it tries `iso_dir` (default `/var/lib/libvirt/images/isos`), then `iso_download_dir` (default `~/isos`). Put the files at these relative paths in either directory; the checksum in each `main.pkr.hcl` must match.

| Template | Windows ISO | VirtIO ISO |
|---|---|---|
| `7/sp1` | `windows/7/Win7_x64.iso` (retail SP1 media, Ultimate edition) | `drivers/virtio-win-0.1.173-4.iso` |
| `8.1/rolling` | `windows/8.1/en_windows_8_1_x64_dvd_2707217.iso` | `drivers/virtio-win-0.1.173-4.iso` |
| `10/22h2` | `windows/10/Win10_22H2_English_x64v1.iso` | `drivers/virtio-win.iso` |
| `11/rolling` | `windows/11/Win11_25H2_English_x64.iso` | `drivers/virtio-win.iso` |
| `server-2025/24h2` | `windows/server-2025/26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_en-us.iso` (evaluation) | `drivers/virtio-win.iso` |

- **Windows 8.1, 10, 11, Server 2025 (evaluation):** download from Microsoft ([Windows 10](https://www.microsoft.com/software-download/windows10ISO), [Windows 11](https://www.microsoft.com/software-download/windows11), [Server evaluations](https://www.microsoft.com/evalcenter/)). Microsoft only hands out session-limited links, so fetch the ISO in a browser and save it under the name above (or change `iso_path` and `iso_checksum`). Windows 8.1 and 7 are no longer offered by Microsoft; use your own retail media or a licensed archive copy.
- **VirtIO drivers:** download `virtio-win.iso` from the [Fedora virtio-win project](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/). Windows 7 and 8.1 need `virtio-win-0.1.173-4.iso` from the `archive-virtio` directory, the last release with drivers for them; newer releases do not.

You supply a valid license for each Windows version; the image carries no product key.

## Notes

- Cloudbase-Init is installed with a generic NoCloud configuration (it reads a `cidata` CD) so the image can take a hostname and password at first boot. Windows 8.1 pins Cloudbase-Init 1.1.6, the last release that runs on it.
- Windows 7 uses BIOS firmware, an `e1000` NIC and WinRM; it gets no Windows Update passes. The others boot with UEFI and use OpenSSH.
- A build uses `qemu-xhci` and a spare virtio-scsi controller where noted in the template, so the installed drivers stay enabled for hosts that attach the disk via virtio-scsi (`virtio-scsi` capability).
- Images are written to `baselines_dir` as `libvirt-windows_<hostname>.qcow2` plus a `.metadata` file.
