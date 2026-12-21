<!-- markdownlint-disable MD033 MD041 -->
<div align="center">

<img src=".github/assets/readme-banner.png" alt="Four pixel-art Recast robots waving hello" width="720">

# OSDCloud

**Install Windows 11 on a device straight from the cloud. No server, image, or task sequence to maintain.**

[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/OSDCloud?label=PowerShell%20Gallery&logo=powershell&logoColor=white&color=0072FF)](https://www.powershellgallery.com/packages/OSDCloud)
[![Downloads](https://img.shields.io/powershellgallery/dt/OSDCloud?label=Downloads&color=1F2A9C)](https://www.powershellgallery.com/packages/OSDCloud)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-F05A28)](LICENSE)

### [📖 Read the documentation](https://www.osdcloud.com/)

[About OSDCloud](https://www.osdcloud.com/osdcloud/about) ·
[Deploy Windows](https://www.osdcloud.com/osdcloud/deploy-osdcloud) ·
[Features](https://www.osdcloud.com/osdcloud/features) ·
[Report an issue](https://github.com/RecastSoftware/RecastOSDCloud/issues)

</div>

---

Start a device from an OSDCloud boot image, choose your options in one window, and select
**Start**. OSDCloud downloads Windows from Microsoft, adds the drivers the device needs, and
gets it ready for its user or Windows Autopilot.

## ✨ Features

- ☁️ **Windows from the cloud:** downloads Windows 11 from Microsoft and verifies it before installing.
- 🪟 **Your choice of Windows:** pick the version, edition, and language. Windows 11 26H2 is the default.
- 🔌 **Drivers matched to the device:** finds driver packs for Dell, HP, Lenovo, Panasonic, and Surface.
- 🖱️ **One simple window:** check the defaults, change what you need, and start.
- 💽 **Choose the target disk:** see which disk will be used before anything is erased.
- 📶 **Wi-Fi support:** connect to a wireless network when your boot image supports it.
- 💾 **USB caching:** keep Windows and driver packs on your USB drive to download less.
- 🚀 **Autopilot ready:** put a clean copy of Windows on a device before Autopilot takes over.
- 💻 **amd64 and arm64:** deploy to Intel, AMD, and Arm devices.

You don't need a license to deploy Windows. A
[Recast license](https://www.osdcloud.com/osdcloud-boot/recast-license) unlocks extra options,
such as custom disk layouts and automatic updates to the Windows catalog.

## ✅ What you need

| | |
| --- | --- |
| **Device** | A UEFI device that is compatible with Windows 11 |
| **Boot image** | A Windows PE (WinPE) image on USB, ISO, or your network |
| **Drivers** | Network and storage drivers for the device, added to the boot image |
| **Internet** | Needed to download Windows and drivers |
| **PowerShell** | Windows PowerShell 5.1 or later, included in your boot image |

> [!TIP]
> **Don't have a boot image?** Build one with
> [OSDCloud Boot](https://www.osdcloud.com/osdcloud-boot). It includes OSDCloud, so there is
> nothing else to install.

## 🚀 Get started

> [!CAUTION]
> **Deploying Windows erases the whole target disk.** Back up anything you need, and check the
> disk name and size before you confirm. Try it on a test device or virtual machine first.

**1. Start the device** from your OSDCloud boot image.

**2. Open OSDCloud.** If it doesn't open by itself, run this in the PowerShell window:

```powershell
Deploy-OSDCloud
```

**3. Check your choices.** Nothing changes on the device until you select **Start**.

**4. Select Start**, then confirm that the disk can be erased. OSDCloud does the rest.

**5. Restart the device** when it finishes, if it doesn't restart by itself:

```powershell
Restart-Computer
```

Windows Setup opens, ready for the user to sign in. For a full walkthrough with screenshots,
see [Deploy Windows](https://www.osdcloud.com/osdcloud/deploy-osdcloud).

### Using your own boot image?

If your WinPE image can install modules from the PowerShell Gallery, add OSDCloud with:

```powershell
Install-Module -Name OSDCloud -SkipPublisherCheck -Force
```

## 🧰 Handy commands

| Command | What it does |
| --- | --- |
| `Deploy-OSDCloud` | Opens OSDCloud so you can deploy Windows |
| `Show-OSDCloudDeviceInfo` | Shows details about the device's hardware |
| `Start-OSDCloudExplorer` | Opens a file browser, which is useful in WinPE |
| `Show-WinpeStartupWifi` | Connects to Wi-Fi (WinPE only) |
| `Get-OSDCloudModuleVersion` | Shows which version of OSDCloud you have |

## 💬 Help and project info

- **Something not working?** [Open an issue](https://github.com/RecastSoftware/RecastOSDCloud/issues).
- **What's new?** Read the [changelog](CHANGELOG.md).
- **Want to help?** See the [contributing guide](CONTRIBUTING.md).
- **Privacy:** each deployment sends pseudonymous analytics. See [what is sent and when](PRIVACY.md).

---

<div align="center">

Made by David Segura at [Recast Software](https://www.recastsoftware.com/) · [GPL-3.0](LICENSE)

</div>
