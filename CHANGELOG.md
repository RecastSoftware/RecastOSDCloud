# Changelog

All notable changes to this project will be documented in this file.

## 26.12.31.1 - December 31, 2026

### Changed

- Skip empty and offline drives during deployment.
- Module version bumped from `26.12.29.1` to `26.12.31.1` (OSDCloud, OSDCloudPost and OSDCloudWinPE).

## 26.12.29.1 - December 29, 2026

### Changed

- Module version bumped from `26.12.25.1` to `26.12.29.1` (OSDCloud, OSDCloudPost and OSDCloudWinPE).

## 26.12.25 - December 25, 2026

### Added

- List every detected disk at startup before the target disk, with the reason each other disk was not selected. In WinPE, warn when the initial target disk is not eligible.
- Write OSDCloud WinPE startup detail (times, paths, driver and robocopy results) to `X:\Windows\Temp\osdcloudwinpe-startup.log`.
- Write Deploy-OSDCloud detail (times, paths, URLs, hashes, DiskPart, bcdboot and 7za output) to `osdcloud-deploy.log` in the `osdcloud-logs` folder.

### Changed

- Show Deploy-OSDCloud startup and all workflow steps as headings and short check lines instead of timestamped lines. Workflow steps show their warnings as `!` lines and no longer write them to the warning stream.
- Report a failed `bcdboot`, `powercfg`, `expand` or `pnputil` command with its exit code instead of continuing silently.
- Show OSDCloud WinPE startup as headings and short check lines instead of timestamped lines. A closed command window is now explained instead of showing only its exit code.
- Module version bumped from `26.12.24.1` to `26.12.25.1` (OSDCloud, OSDCloudPost and OSDCloudWinPE).

### Fixed

- Allow Target Disk selection and disk preparation when WinPE is started by PXE (`PEBootType` is `Remote` or `RemoteV6`), which has no boot-source drive.
- Allow QEMU, VMware and VirtualBox guest disks on an emulated controller as target disks. Mounted VHDs and USB disks remain excluded.

## 26.12.24 - December 24, 2026

### Added

- WinPE profiles accept `osdcloudWinPE.requiresModule`, `installModule`, `updateModule` and `updateRequiresModule`. At startup OSDCloudWinPE installs or updates the listed modules, and unpinned PowerShell Gallery required modules are updated when `updateRequiresModule` is set.
- Add partitioning and disk-clearing diagnostics, including drive-letter conflict handling when a cached Windows image is reassigned during partitioning.

### Changed

- Update the default WinPE profiles to the new module settings.
- Improve disk clearing and partitioning logging, and expand the disk troubleshooting guide.
- Module version bumped from `26.12.22.1` to `26.12.24.1` (OSDCloud, OSDCloudPost and OSDCloudWinPE).

## 26.12.20 - December 20, 2026

### Added

- Add Target Disk selection to the default and Recast deployment windows.
- Identify and protect WinPE boot-source disks during target disk selection and preinstall operations.

### Changed

- Improve disk discovery and eligibility checks, including Hyper-V guest and optical-boot scenarios.
- Improve USB drive-letter handling and validation during disk preparation.
- Encode DiskPart scripts as UTF-8 and improve DiskPart logging.
- Module version bumped from `26.12.18.1` to `26.12.20.1`.

## 26.12.18 - December 18, 2026

### Added

- Added an operating system catalog snapshot for Windows 11 build `26300.10251`.

### Changed

- Refreshed the HP, Microsoft Surface and Lenovo driver pack catalogs.
- Module version bumped from `26.12.17` to `26.12.18.1` (OSDCloud, OSDCloudPost and OSDCloudWinPE).

## 26.12.17 - December 17, 2026

### Added

- OSDCloudWinPE connects to Wi-Fi before the BootMenu opens. During **Initialize network**, after wpeinit, `Initialize-WinpeStartupWifi` adds the boot image Wi-Fi profiles and, when offline, tries the automatic profiles for up to 30 seconds each (Esc stops waiting). On WinRE with the wireless components and a wireless adapter, the BootMenu window has a **Wi-Fi** page that lists networks in range and connects to Open and WPA/WPA2/WPA3-Personal networks. The page's **Disconnect** button disconnects wireless adapters without deleting saved profiles, and **Details** shows Wi-Fi connection information (`netsh wlan show interfaces`) and IP information (`ipconfig /all`); the window opens on it when there is no internet connection. Without the window (one profile, no profiles or `-CLI`) the console Wi-Fi selector still runs when offline. The `-SkipWiFi` parameter of `Invoke-OSDCloudBootMenu` is removed, and the `osdcloudBootStartup.wifi` profile setting is accepted but ignored. The legacy `Invoke-WinpeStartup` is unchanged.
- The OSDCloud BootMenu window minimizes the startup console while it is displayed and restores it after **Start** (or if the window fails). `Test-OSDCloudBootMenu` previews leave the console unchanged. The window title is now `OSDCloud BootMenu <version>` (was `Recast Software - OSDCloud BootMenu <version>`).
- OSDCloudWinPE imports WLAN profiles staged by OSDCloud Boot. When the startup Wi-Fi step finds no connection, `Import-WinpeStartupWifiProfiles` adds every `X:\WinpeStartup\core\<name>\wlan-profiles\*.xml` (in `order.json` order) with `netsh wlan add profile`, connects to the automatic profiles in order until the internet is reachable, and otherwise opens the Wi-Fi selector as before. Profiles are also added when already connected. Requires a Recast license.
- Microsoft Connected Cache support. When `OSDCLOUD_DOCACHEHOST` (`host` or `host:port`) is set in WinPE, the Windows image is downloaded from the cache as `http://<cache><path>?cacheHostOrigin=<original host>`. The download resumes from the original Microsoft host when the cache makes no progress, and the catalog hash is verified. Without the variable, downloads are unchanged.
- New `step-update-connectedcachepolicy` step in every workflow task. It sets a temporary Delivery Optimization `DOCacheHost` policy in the applied Windows image (cache on port 80 only). `SetupComplete.cmd` removes it; a scheduled task registered from the `specialize` pass also removes it after MDM enrollment, after Windows Setup finishes or after 12 hours. The step adds a `RunSynchronous` command to `Windows\Panther\Unattend.xml`.

### Changed

- Rename OSDCloud BootMenu to **OSDCloud WinPE** in the OSDCloudWinPE module, with no aliases: `Invoke-OSDCloudWinPE`, `Test-OSDCloudWinPE`, `Protect-OSDCloudWinPEProfileString` and `Unprotect-OSDCloudWinPEProfileString` replace `Invoke-OSDCloudBootMenu`, `Test-OSDCloudBootMenu`, `Protect-OSDCloudBootString` and `Unprotect-OSDCloudBootString`. Profiles move from `core\bootmenu-profiles\<id>\osdcloudbootmenu.json` to `core\osdcloudwinpe-profiles\<id>\osdcloudwinpeprofile.json`, the `osdcloudBootStartup` section is now `osdcloudWinPE`, `OSDCLOUDBOOTMENU_PROFILE` is now `OSDCLOUDWINPE_PROFILE`, encrypted tokens use the `OSDWS1` prefix (was `OSDBS1`), and the log is `osdcloudwinpe.log`. Existing BootMenu profiles must be renamed and re-encrypted. Legacy `Invoke-WinpeStartup` and `core\winpestartup-profiles` are unchanged.
- OSDCloud BootMenu startup status lines now use the same ISO timestamp as USB drive-letter messages. Routine progress is DarkGray; color is reserved for notable waits, successful outcomes and warnings/errors. Fixed-pause messages are replaced with firewall and boot-info progress, while DHCP lease renewal remains visibly marked.
- Use the name **OSDCloud Post PreOOBE** consistently in window titles, status and log messages, the `OOBE.cmd` failure message and documentation. Command, module, file and log names such as `Invoke-OSDCloudPreOOBE` and `OSDCloudPreOOBE.log`, and the `:: RecastOSDCloud PreOOBE` block markers, are unchanged.
- Stop reading `ID_REGISTEREDEMAIL` and the license email: `OSDCoreDevice` no longer has `idRegisteredEmail` (personal information), and the registered message no longer shows an email. `idRegisteredLicense` is unchanged.
- OSDCloud BootMenu honors an optional `OSDCloud\core\bootmenu-profiles\order.json` (`schemaVersion` 1, `profiles` list of `info.id` GUIDs) written by the OSDCloud Boot builder. Ordered profiles are listed first in that order; unlisted profiles follow sorted by name, and a malformed file is ignored with a warning.
- Sort OSDCloud BootMenu profiles by name (`info.name`) instead of profile path in the selection window, the `-CLI` numbered prompt and `Test-OSDCloudBootMenu`. Path is the tiebreaker for profiles with the same name.
- Merge the standalone OSDCloudPreOOBE and OSDCloudSetupComplete modules into a single `OSDCloudPost` module (`OSDCloud\core\modules\OSDCloudPost`) that exports `Invoke-OSDCloudPreOOBE` (alias `OSDCloudPreOOBE`) and `Invoke-OSDCloudSetupComplete`. One `step-update-osdcloudpost` step replaces `step-update-preoobe` and `step-update-setupcomplete`, stages the module to `C:\Windows\Setup\Modules\OSDCloudPost`, and removes the retired module folders. Logs, the driver-pack handoff file and the batch block markers are unchanged.
- Add an **OSDCloud Post** section to the `recast` deployment window with a **WinPE Post Action** dropdown and **Windows Update - OS** and **Windows Update - Drivers** toggles. Cleared toggles start those PreOOBE tasks unchecked through `C:\Windows\Setup\Scripts\OSDCloudPost.json`. The section is collapsible like **Device and Identity**, its header summarizes the post action and selected Windows Update tasks, defaults the post action to `Restart` unless `-PostAction` is passed, and expands with a warning when no internet access is detected at launch.
- Make **Deployment Settings** in the `recast` deployment window collapsible. It still opens expanded, and when collapsed its header summarizes the task sequence, operating system, language, edition and activation.
- The PreOOBE window title is now `Recast Software - OSDCloud Post <version> PreOOBE` (was `OSDCloud PreOOBE <version>`).
- PreOOBE Windows Update tasks now end **Skipped** instead of **Failed** (and never pause) when connectivity or Wi-Fi recovery errors. Wi-Fi recovery is not offered again after it fails in the same session.
- Rename the PreOOBE tasks **Update Windows 11** and **Update Drivers** to **Windows Update - OS** and **Windows Update - Drivers**.
- Rename the `recast-winui-dark` workflow to `recast`. Use `Deploy-OSDCloud -WorkflowName recast`; deployment settings and task behavior are unchanged.
- Store USB and ProgramData OS catalogs under `OSDCloud\core\operatingsystems` and discover BootMenu Profiles under `OSDCloud\core\bootmenu-profiles`. Existing data is not migrated.
- OSDCloudPost discovers drive-hosted content under `OSDCloud\post` instead of `OSDCloud\core`: PreOOBE applications in `<drive>:\OSDCloud\post\PreOOBE` and SetupComplete scripts in `<drive>:\OSDCloud\post\SetupComplete`. The old `OSDCloud\core\PreOOBE` and `OSDCloud\core\SetupComplete` folders are no longer searched; move existing content.
- Move bundled standalone modules from `OSDCloud\modules` to `OSDCloud\core\modules` and update PreOOBE and Boot image staging paths.

### Fixed

- Fix `step-Add-WindowsDriver-OemWinRE` never adding the WinPE drivers to WinRE. The mount result was discarded, so `winre.wim` was mounted and saved without any driver injection.
- Fix keyboard navigation in the `recast` deployment GUI: focus Start initially, use a text-only default Start button, and allow Tab/Shift+Tab through settings and actions. The status bar now shows manufacturer, model and product.
- Synchronize internet time before HTTPS probes and updates, so an incorrect clock does not block certificate validation. Log clock corrections and time-source failures without changing the time zone or bypassing TLS validation.
- Fix PreOOBE internet time sync and the Date, Time & TimeZone dialog setting the clock to the UTC value as local time. Windows PowerShell `Set-Date` ignores `DateTimeKind`, so both now apply local time in the running OS time zone.
- PreOOBE logs the running OS date, time and time zone at start, shows them in the status bar using the OS locale, waits with a `Starting in 10 seconds` countdown before each task, and pauses after an Update Windows 11 failure so the clock can be corrected before Retry or Continue.
- PreOOBE task output shows short error messages; full exceptions and stack traces are written only to the log. The title reads `Recast Software - OSDCloud PreOOBE <version>`, the running account moves to a title-bar person icon tooltip, the status bar shows only the clock, and **Cancel step** is renamed **Skip Step**.
- PreOOBE runs Install staged drivers first, since OEM drivers may be needed for connectivity and time sync. For demos, the window waits for **Start** before running tasks, the step button reads **Start** during each countdown to begin that step immediately, and a **Continue to OOBE** button replaces the 15-second automatic completion countdown. A collapsible left pane lists each step with a checkbox; unchecking a step before it starts skips it. The resize border is widened to 8 pixels without changing the visible border.
- Fix the PreOOBE connectivity probe failing with "The remote certificate is invalid". `https://www.msftconnecttest.com` serves a mismatched Akamai certificate; the probe now checks NCSI over HTTP and validates HTTPS against `https://sls.update.microsoft.com/`. Certificate failures log TLS, certificate chain, proxy, DNS and time-service diagnostics and run a ±1 hour clock shift test that always restores the clock.
- Keep OOBE and SetupComplete menus topmost after rendering so ordinary Windows Setup windows cannot cover them. Log activation, topmost state and window bounds instead of claiming rendering proves visibility.

### Removed

- OSDCloud BootMenu no longer applies Import Packs or Build Packs. `X:\OSDCloud\boot-packs` and selected-profile `boot-packs` folders are ignored, and their `.env`, `.reg`, `.cer`, and script items are no longer imported or run. `osdcloudbootmenu.json` profiles containing `osdcloudBoot.buildPacks` or `osdcloudBoot.importPacks` are rejected with a message to delete the property. Normal `WinpeStartup\core` and selected-profile assets are unchanged.

### Added

- Add the standalone `OSDCloudSetupComplete` module and `Invoke-OSDCloudSetupComplete` for sequential, noninteractive PowerShell packages with device conditions, optional local copying, and retained runtime/output logs. The two dark workflows stage its synchronous SetupComplete hook without changing PreOOBE. Includes five PreOOBE-style configuration examples; actual first-boot AMD64/ARM64 invocation still requires deployment validation.
- PreOOBE discovers custom PSAppDeployToolkit applications in `%SystemRoot%\Setup\PreOOBE` and each drive's `OSDCloud\post\PreOOBE` folder. Checked application tasks run silently after Update Drivers; drive-hosted names include the drive letter, and unchecked tasks are skipped.
- Added OSDCloudPreOOBE automated OEM driver installation, Update Windows 11 and Update Drivers in the two existing dark task sequences, with update cancellation, connectivity-based offline skips, detailed task/installer diagnostics and a 15-second automatic completion countdown. Scripts and calendar tools move to the title bar. Wireless recovery is design-only for a future iteration.
- OOBE's standalone menu now offers Windows 11 software and driver updates through inbox Windows Update Agent, with responsive progress, per-update failure/HRESULT reporting, safe cooperative cancellation and reboot-required reporting without automatic reboot.
- Added a self-contained Windows PowerShell 5.1 technician menu at the end of `OOBE.cmd` in both `recast` tasks. It opens at the top-left with BootMenu-style caption controls and a title-bar Shell menu for CMD Prompt/Windows PowerShell, opens setup scripts in Notepad, and returns 0 when closed. It also provides Date, Time and TimeZone settings. Includes an embedded console-session launcher, explicit failure logging, and an inert preview. Actual first-boot behavior on AMD64 and ARM64 still requires deployment validation.
- Added the `recast-mui-light` workflow (`Deploy-OSDCloud -WorkflowName recast-mui-light`). It keeps the `recast` tasks, OS settings, single-page layout, and deployment behavior, restyled in the light Recast Portal look with Material Design 3 controls: an OSDCloud by Recast title bar, a navy announcement banner, white cards, outlined dropdowns with floating labels, and a blue Start button. The UI uses MaterialDesignInXamlToolkit 5.4.0 (MIT), bundled in `OSDCloud\types\materialdesign` for Windows PowerShell and PowerShell 7. If those assemblies cannot be loaded, the default workflow UI is shown instead.
- Added the `recast-winui-light` workflow (`Deploy-OSDCloud -WorkflowName recast-winui-light`). It is the `recast` single-page layout in a light theme: a white title bar and cards on a light gray background, navy text, Recast blue accents, and the OSDCloud by Recast logo.

### Changed

- Move `New-WinpeStartupProfile` to private module scope; it is no longer exported as a public cmdlet.
- Remove PreOOBE's per-update Skip buttons; retain safe active-update cancellation and automatic offline skips.
- Renamed the standalone OOBEMenu runtime and staging step to OSDCloudPreOOBE and step-update-preoobe; legacy managed batch invocations are migrated. The runtime no longer accepts the menu's Phase parameter.
- Stage the interactive menu only as the final OOBE.cmd block, removing legacy managed SetupComplete invocations. OOBE now offers clock and both update actions; update output fills the available height when resized.
- Moved OOBE and SetupComplete shell shortcuts into a dark title-bar Shell dropdown matching the deployment GUI.
- Setup menu titles identify their callers as `OSDCloud - OOBE.cmd` and `OSDCloud - SetupComplete.cmd`. Removed introductory technician/setup text for a minimal interface.
- Earlier workflow renames: `refreshalt` became `recast-winui-dark` (now `recast`), the former `recast` became `recast-mui-light`, and `refresh` became `recast-demo-01`.
- The `recast` deployment UI combines Device and Identity into a single collapsible bar, initially collapsed to leave more room for deployment settings.

## 26.11.1 - November 1, 2026

### Added

- `Invoke-OSDCloudBootMenu` applies licensed OSDCloud Import Packs. Packs in `X:\OSDCloud\boot-packs` are expanded into WinpeStartup Core assets before the environment is initialized, and their Execute scripts run before the BootMenu is shown. Packs in the selected profile's `boot-packs` folder are expanded, imported, and run after that profile's assets are imported.
- `osdcloudbootmenu.json` accepts `osdcloudBoot.buildPacks` and `osdcloudBoot.importPacks` Pack references (`id`, optional `name`).
- Added `refresh` and `refreshalt` workflows (`Deploy-OSDCloud -WorkflowName refresh` or `refreshalt`). Both keep the default workflow's tasks, OS settings, and deployment settings behavior and use the dark OSDCloud Boot and BootMenu style with a custom title bar and the Recast logo. `refresh` uses a collapsible sidebar with Deploy, Device, Identity, Logs, WMI, and Tools pages. `refreshalt` shows Device, Identity, and Deployment Settings cards on one page with Logs, WMI, Shell, and Privacy menus in the title bar. In both, pressing Enter does not start a deployment, and Cancel closes the window without deploying.
- `Test-OSDCloudBootMenu` opens the BootMenu window in full Windows for testing. It shows discovered profiles (or sample profiles when none are found), returns the selected profile without running it, and only reports the keyboard layout command it would run.

### Changed

- The BootMenu profile window uses the OSDCloud Boot style: a custom title bar reading `Recast Software - OSDCloud BootMenu <version>`, the Recast logo at the bottom left, and a collapsed left menu with Keyboard Layout and OSDCloud Explorer shortcuts. Selecting a keyboard layout applies it immediately.
- Module version bumped from `26.10.16.2` to `26.11.1`.

## 26.10.16.2 - October 16, 2026

### Added

- Added `ContentInternet` and `ContentLocal` to deployment results, the completion summary, CLIXML exports, and analytics. Internet totals combine local and USB-cache download totals; local totals include only pre-existing content copied for deployment, rounded once from its original byte total. Both remain null until content is acquired.
- Added focused tests for content-source totals and `ModelDrivers` result reporting.

### Fixed

- Corrected `ModelDrivers` result reporting to omit the retained OEM archive filename; its size reflects the staged local driver files.

### Changed

- Module version bumped from `26.10.16.1` to `26.10.16.2`.

## 26.10.16.1 - October 16, 2026

### Added

- Added `$global:OSDCloudResults` for `Deploy-OSDCloud` GUI and `-CLI`, with lifecycle status, a reduced deployment summary, whole-second workflow duration, and CLIXML snapshots in the current TEMP and deployed Windows TEMP when available.
- Added detailed OS and driver-pack acquisition reporting, including separate download, USB-cache, copy, and expansion timings; acquired sizes; transfer totals; whole-MB/s rates; network category; and `ContentSource`. The console summary omits phase and rate details while exports and analytics retain them.
- Added a reduced `OSDCloudResults` event after started deployments, alongside the unchanged start event. The new event uses an explicit property allowlist and excludes raw device and license identifiers, local paths, URLs, and exception messages.
- Added focused tests for results lifecycle and serialization, timing and acquisition accounting, deployment completion, and result-event behavior.

### Fixed

- Included a required registry command when applying Windows images.

### Changed

- Module version bumped from `26.10.15.1` to `26.10.16.1`.

## 26.10.15.1 - October 15, 2026

### Added

- Added a refreshed Windows 11 26H2 OS catalog snapshot for build `26300.9711`.
- Added full destination-path messages after successful OS catalog saves to the module and each eligible USB volume.
- Added automatic OS catalog refresh before deployment OS selection. Automatic and direct `Update-OSDCloudCoreCatalogOS` calls require a valid Recast license; missing, invalid, or failed license lookups skip updates. Licensed update failures warn and retain existing catalogs. Validated catalogs are published to the module and copied to writable, online USB volumes labeled OSDCloud at `OSDCloud\catalogs\operatingsystems`. Existing catalog indexing remains available without a license, including read-only sources.
- Added selected WinpeStartup profile-folder imports for `*.env` (including hidden `.env`), `winpe-reg\*.reg`, and `winpe-root-cer\*.cer`. Core and profile asset imports require a valid Recast license; profile JSON loading, JSON environment values, and built-in shell setup remain available without one. Imports are sorted and nonrecursive, warn and continue on failures, and profile environment files take precedence over Core, shell defaults, and JSON environment values.
- Added a workspace Recast license-gating skill defining feature gating as requiring a valid Recast license rather than registration status.
- Added `Deploy-OSDCloud -Incognito` for testing unregistered behavior in CLI and GUI without changing saved license or analytics state.
- Added licensed-only CLI and GUI disk customization parameters for OS/recovery labels and system/OS/recovery partition sizes. A valid Recast license is required; registration alone does not qualify. Existing defaults are preserved when omitted; fixed OS sizing requires at least 32GB, preserves the requested recovery size, and leaves excess space unallocated.
- Added disk-layout validation before destructive workflow operations and expanded target-disk validation, selection, and confirmation handling. Refined GPT/MBR partition sizing and recovery partition handling.
- Added WinpeStartup configuration options for startup commands and behavior.

### Fixed

- Required a valid Recast license through `Test-OSDCoreLicense` for automatic keyboard-layout-to-`OSLanguageCode` selection, rather than registration alone. Unlicensed deployments quietly use `en-US`; explicit language selection remains ungated. USB cache language inference now relies on the command's shared valid-license gate instead of an additional registration check.
- Standardized catalog refresh, WinpeStartup asset imports, and disk customization on the shared `Test-OSDCoreLicense` validity check. Missing, invalid, or failed license lookups deny access; explicit disk overrides warn once and use defaults, while catalog refresh and startup assets quietly skip.
- Fixed `Deploy-OSDCloud -Incognito` to simulate a missing Recast license for license-gated features, including OS catalog refresh. The saved license is unchanged, and normal license discovery resumes on the next launch.
- Fixed disk and USB partition retrieval and deployment disk references across preinstall steps; exclude offline and unsupported disks from disk selection.
- Fixed Windows image expansion to include a required registry command.

### Changed

- Module version bumped from `26.10.13.1` to `26.10.15.1`.

## 26.10.13.1 - October 13, 2026

### Added

- Added `New-WinpeStartupProfile` to author named startup profiles in existing Boot-Assets and on writable USB volumes labeled OSDCloud. Writes all startup settings using bundled OSDCloud defaults in grouped property order, records the current username and profile name in environment metadata, opens saved profiles in Notepad, and supports safe replacement with `-Force` and `-WhatIf`/`-Confirm`.
- Added focused tests for profile serialization, destination discovery, permissions, overwrite protection, and module exports.

### Changed

- Module version bumped from `26.10.10.1` to `26.10.13.1`.

## 26.10.10.1 - October 10, 2026

### Added

- Expanded the OSDCore device inventory with processor, physical memory, and network adapter IPv4 details, and added a physical memory diagnostic log.
- Expanded `Show-OSDCloudDeviceInfo` to display device and BIOS identity, processor details, memory capacity and configuration, disk drives, and network adapters with IPv4 addresses. Warn when physical memory is below 6 GB; serial number and UUID remain suppressed for privacy.
- Added tests for hardware inventory collection and device information display, including initialization and unavailable-data scenarios.

### Changed

- Renamed time synchronization status messages from "System DateTime" to "Device DateTime" for clearer reporting.
- Module version bumped from `26.10.6.1` to `26.10.10.1`.

## 26.10.6.1 - October 6, 2026

### Added

- Added WinpeStartup logging to `X:\Windows\Temp\winpestartup.log`; transcript start and stop failures warn without preventing startup.
- Import registry files from `X:\WinpeStartup\core\*\winpe-reg\*.reg` and certificates from `X:\WinpeStartup\core\*\winpe-root-cer\*.cer` during environment setup. Files are processed in sorted path order, and discovery, import, or launch failures warn and continue.
- Import process environment defaults from `X:\WinpeStartup\core\*\*.env`, including hidden `.env` files, in sorted path order before shell and selected-profile overrides. Entries use literal single-line assignments; invalid entries and file failures warn and continue without logging values.
- Added tests for profile discovery, environment defaults, startup logging, and registry and certificate imports.

### Changed

- WinpeStartup profile discovery now supports `<ProfileName>\winpestartup.json` folders while retaining support for legacy root-level JSON profiles.
- Module version bumped from `26.10.4.1` to `26.10.6.1`.

### Removed

- Removed the obsolete `OSDCloud German CLI` startup profile.

## 26.10.4.1 - October 4, 2026

### Changed

- Standardized `WinPEStartup` naming to `WinpeStartup` across exported startup cmdlets, private helpers, source folders and files, internal calls, status messages, and function help.
- Updated module defaults and the bundled OSDCloud startup profile to use the `Invoke-WinpeStartup:` JSON key prefix. Startup driver, file, and profile discovery now consistently references `WinpeStartup\Drivers`, `WinpeStartup\Files`, and `WinpeStartup\profiles`.
- Updated the module description, README command reference, deployment and troubleshooting guides, startup documentation, feature and privacy documentation, and profile-authoring guidance to use the same naming.
- Retained existing PEStartup compatibility aliases and updated their targets to the standardized cmdlet names. This release changes capitalization only; startup parameters, defaults, and deployment behavior are unchanged.
- Module version bumped from `26.10.2.1` to `26.10.4.1`.

## 26.10.2.1 - October 2, 2026

### Added

- Added ModelDrivers cache discovery for `modeldrivers-amd64` and `modeldrivers-arm64`, including model identity and build metadata, and deployment support for the newest eligible folder matching device manufacturer/product and architecture.
- Added inventory-only WinPEDrivers cache discovery for `winpedrivers-amd64` and `winpedrivers-arm64`, using the same folder naming and metadata as ModelDrivers.
- Added tests for ModelDrivers discovery, validation, path resolution, staging, deployment initialization, and cache inventory.
- Added `-PostAction` to `Deploy-OSDCloud` to select the action taken after a successful workflow.

### Changed

- Prefer ModelDrivers over OEM driver packs regardless of descriptive model text or deployed OS build. CLI always uses eligible ModelDrivers; the GUI defaults to ModelDrivers when available but honors explicit None and Microsoft Update Catalog selections.
- Validate ModelDrivers sources before disk clearing, retain volume identity across USB drive-letter changes, exclude sources on local disks that will be cleared, and stop explicitly if a selected source cannot be safely re-resolved or staged.
- Improve driver-pack, firmware, Microsoft Update Catalog, and driver export workflows with clearer validation, progress reporting, and error handling.
- Improve PowerShell module save/update, EULA update, workflow finalization, and log/temp cleanup steps with clearer progress and error reporting; refine system date/time synchronization messages and log copying.
- Update boot-device, cache, and deployment customization documentation, including architecture-specific USB boot labels and the OEM DriverPack step name.
- Refresh the HP driver pack catalog and update dependency versions.
- Module version bumped to `26.10.2.1`.

## 26.9.30.1 - September 30, 2026

### Added

- Added a manifest-driven synchronization check for canonical operating-system functions and catalog XML files shared with the OSD module.
- Added a read-only GitHub Actions workflow that detects operating-system parity drift against `OSDeploy/OSD`.

### Changed

- Module version bumped to `26.9.30.1` and the module description updated to identify the Windows 11 26H2 GA release.
- Made bundled operating-system catalogs win when an external catalog has the same build revision, while preserving higher-revision external overlays.
- Merged the OSD and OSDCloud catalog projections into `Get-OSDCoreOperatingSystems`, retaining each module's native property schema.
- Updated deployment initialization, operating-system selection, default OS resolution, catalog refresh, maintenance guidance, and function help to use the unified provider and synchronized catalog model.
- Unified the shared private core utilities with OSD and renamed the centralized download helper to `Invoke-RecastOSDDownloadFile`.

### Fixed

- Made HP driver pack catalog release-date parsing culture-independent.
- Corrected the shared download helper's forced WebClient path so it no longer overwrites the typed switch parameter.

### Removed

- Removed the redundant private `Get-OSDCloudCoreOperatingSystems` provider after migrating its callers to the unified function.
- Removed the legacy `Invoke-OSDCloudDownloadFile` command name.

## 26.9.29.1 - September 29, 2026

### Added

- Added Windows 11 26H2 operating system catalog support for build `26300.9457` on amd64 and arm64.
- Added `SetupComplete.cmd` and `OOBE.cmd` initialization after Windows image expansion for post-installation tasks.

### Changed

- Module version bumped to `26.9.29.1` and identified as the Windows 11 26H2 release.
- Changed the default Windows 11 release from 25H2 to 26H2 across deployment workflows, USB cache updates, operating system selection helpers, and the default workflow UI.
- Updated Microsoft Update Catalog driver searches to prioritize 26H2 before earlier Windows releases.
- Refreshed the HP driver pack catalog.
- Updated generated Lenovo and Microsoft Surface driver pack installation scripts with RecastOSDCloud branding.
- Updated deployment documentation and catalog and workflow maintenance guidance for Windows 11 26H2.

## 26.9.25.1 - September 25, 2026

### Added

- Added private operating system catalog refresh support that downloads and validates the current Windows products catalog, publishes it to the module, and synchronizes it to eligible OSDCloud drives.
- Added centralized Windows build conversion for operating system name and release metadata, including Windows 11 26H1 build `28000`.
- Added author and profile environment variables to the bundled OSDCloud WinPE startup profile.

### Changed

- Module version bumped to `26.9.25.1` and the preview designation was removed from the module description.
- Renamed bundled operating system catalogs to include their build and media release timestamp, corrected the Windows 11 25H2 catalog snapshot mapping, and updated catalog maintenance guidance for the new naming format.
- Updated operating system catalog initialization to validate timestamped identities, expose build metadata on catalog records, and use the centralized build conversion helper.
- Updated module loading to exclude Pester test files from function discovery.
- Standardized deployment version, system clock, TPM, Autopilot, and Secure Boot status messages.

## 26.9.24.1 - September 24, 2026

### Added

- Added WinPE startup profile support for process-scoped environment variables through an `Environment` or `env` object, including validation and inheritance by child PowerShell sessions.
- Added operating system catalog discovery from ProgramData and mounted drive `OSDCloud\catalogs\operatingsystems` directories, selecting the latest valid catalog revision for each major build.
- Added the Windows 11 25H2 operating system catalog for build `26200.9457` and restored builds `26200.8653` and `26200.8873` to the active catalog set.

### Changed

- Module version bumped to `26.9.24.1`, removed the `preview` prerelease tag, and identified the module as the Workplace Ninja Summit release.
- Updated WinPE startup profile documentation and the `author-winpe-profile-json` Copilot skill with environment variable behavior and examples.
- Updated bundled WinPE startup defaults to show device information without automatically starting `Deploy-OSDCloud`, and removed the redundant bundled `DeviceInfo.json` profile.
- Updated driver pack catalog initialization to refresh supported OEM catalogs without requiring a registered license and to fall back silently to bundled data when an update fails.
- Refreshed the HP driver pack catalog.
- Changed successful operating system cache hash verification messages to dark green.

## 26.9.12 - September 13, 2026

### Added

- Added the `author-winpe-profile-json` Copilot skill with WinPE startup profile properties, command behavior, examples, and validation guidance.

### Changed

- Module version bumped to `26.9.12` and marked as a `preview` prerelease.
- Updated module description, tags, project URL, and GPL 3.0 license URL for the RecastSoftware repository.
- Renamed the bundled `PS DeviceInfo.json` WinPE startup profile to `DeviceInfo.json`.
- Simplified WinPE startup profile selection output to show the profile base name and full path.
- Renamed the deployment analytics event from `deploy-osdcloud-dev` to `Deploy-OSDCloud` and removed the registered email address from its properties.

### Removed

- Removed the deprecated `Initialize-WinpeStartupScript` helper and obsolete startup, main, and shutdown script initialization references.

## 26.9.8.1 - September 8, 2026

### Added

- Added deployment disk selection and expanded deployment disk validation.
- Added OSDeploy license registration, license state management, and license help output.
- Added verbose workflow step diagnostics for deployment troubleshooting.
- Added WinPE startup profiles for restart and shutdown actions.
- Added a WinpeStartup guide and updated deployment, troubleshooting, and unattended USB documentation.

### Changed

- Module version bumped to `26.9.8.1`.
- Consolidated deployment, workflow, and device state objects used across deployment execution.
- Improved operating system and driver pack cache object handling, including deployment catalog state scoping and registered catalog refresh behavior.
- Preserved operating system language selections through deployment parameter resolution.
- Improved device identity handling and hashed the device identifier used for telemetry.
- Renamed device identity and license properties to use the current core naming conventions.
- Refreshed WinpeStartup initialization, command execution, module update, Wi-Fi, USB, and device error handling paths.
- Updated workflow step logging, status output, target disk checks, driver pack checks, and Windows image validation.
- Refactored driver pack catalog retrieval and update functions across Dell, HP, Lenovo, Panasonic, and Surface catalogs.
- Updated Windows 11 25H2 operating system catalog content to build `26200.9168`.
- Refreshed Dell and HP driver pack catalogs and Surface driver pack URLs.
- Updated deployment, feature, privacy, and workflow documentation and standardized Recast status messages.

### Removed

- Removed retired workflow assets and legacy workflow UI projects from unused channels.

## 26.8.10.1 - August 10, 2026

### Added

- Added `Initialize-DeployOSDCloud` as the new deployment initialization implementation with expanded deployment/device state handling and validation flow.
- Added cache and validation helpers across core systems:
  - `Initialize-OSDCoreCache`
  - `Get-OSDCoreDriverPackCacheObject`
  - `Get-OSDCoreOperatingSystemCacheObject`
  - `Test-OSDCoreDriverPackCloudObject`
  - `Test-OSDCoreOperatingSystemCloudObject`
- Added workflow operating system helper functions:
  - `Get-OSDCloudWorkflowSettingsOSFile`
  - `Resolve-OSDCloudWorkflowOSActivation`
  - `Test-OSDCloudWorkflowSettingsOS`
- Added deployment hardware override support for workflow-driven operating system selection constraints.
- Added deployment and device state snapshot exports for the revised deployment initialization flow.
- Added module driver pack catalog export support for temporary XML snapshots.
- Added repository documentation pages `docs/about_osdcorecache.md`, `docs/about_osdcoredevice.md`, and `docs/about_winpestartup.md`.
- Added the `osdcore-operating-system-cloud-object` Copilot skill for core operating system object mapping and maintenance.

### Changed

- Module version bumped to `26.8.10.1`.
- Refactored deployment initialization by replacing `Initialize-OSDCloudDeploy` usage with `Initialize-DeployOSDCloud` across deployment entry points (`Deploy-OSDCloud`, `Deploy-OSDCloudCLI`, and `Deploy-OSDCloudGUI`).
- Renamed module catalog initializer functions to align naming and intent:
  - `Get-ModuleCoreDriverPacks` -> `Initialize-ModuleCoreDriverPacks`
  - `Get-ModuleCoreOperatingSystems` -> `Initialize-ModuleCoreOperatingSystems`
- Centralized and reorganized cache handling by moving cache helpers from `private/core-device/` to `private/core-cache/` and improving USB cache object refresh behavior.
- Improved deployment startup behavior by continuing after initialization, removing unreachable initialization code, using resolved operating system cloud objects, and warning when custom workflow settings are supplied.
- Improved core operating system and driver pack selection reliability by validating cloud/cache objects, normalizing schema handling, and supporting file-path based operating system URL checks.
- Improved cache, operating system URL, device identity, and catalog initialization status logging for clearer troubleshooting.
- Improved workflow operating system resolution and parameter flow by centralizing OS settings selection and activation resolution logic.
- Updated workflow and task execution scripts with standardized informational logging markers and aligned step/test behavior for target disk, driver pack, and Windows image validation.
- Updated WinpeStartup components, including Wi-Fi and USB drive-letter initialization paths, to align with the revised deployment/core orchestration flow.
- Updated Microsoft Update Catalog save helpers and related driver workflow step behavior to match revised validation and logging patterns.
- Updated workflow UI `MainWindow` scripts across classic, default, dev, insiders, and vNext channels for consistency with the updated deployment flow.
- Updated repository guidance in Copilot instruction assets and catalog update instructions.

### Removed

- Removed legacy `Initialize-OSDCloudDeploy.ps1` in favor of `Initialize-DeployOSDCloud.ps1`.

## 26.8.18.1 - August 18, 2026

### Added

- Added Windows 11 25H2 operating system catalog build `26200.9168`.

### Changed

- Module version bumped to `26.8.18.1`.

## 26.8.5.1 - August 5, 2026

### Added

- Added core device cache helpers: `Get-OSDCoreCacheContent`, `Get-OSDCoreCacheDrive`, `Get-OSDCoreCacheUSBPath`, and `Test-OSDCoreCacheUSB`.
- Added `Update-RecastOSDCloudUSBCache` for USB cache refresh and maintenance workflows.
- Added `ConvertTo-TrimmedString` private helper for normalized string handling.
- Added `Get-ModuleCoreDriverPacks` and `Get-OSDCoreDriverPackCatalogSurface` to the reorganized core driver pack pipeline.
- Added `Get-OSDCoreOperatingSystems` and `Set-OSDCoreOperatingSystemCloudObject` for core operating system catalog selection.

### Changed

- Module version bumped to `26.8.5.1`.
- Refactored core device initialization into `Initialize-OSDCoreDevice` and updated deployment flow wiring.
- Reorganized core helper layout by moving driver pack and operating system catalog functions out of `private/core/` into `private/core-driverpack/` and `private/core-operatingsystem/`.
- Updated `Initialize-OSDCloudDeploy` to consume `Get-ModuleCoreDriverPacks`.
- Renamed and relocated date/time sync helper from `Sync-OSDCloudDateTime` to `Sync-OSDCoreDateTime`.
- Updated `Show-OSDCloudDeviceInfo` implementation and related help output.
- Refreshed workflow and UX assets across classic, default, dev, insiders, and vNext channels, including `MainWindow.xaml` updates.
- Updated disk, workflow task, and driver step scripts for alignment with the reorganized core helper model.
- Updated repository documentation and guidance including `README.md`, Copilot instructions, workflow task instructions, and Surface catalog maintenance skill assets.

### Removed

- Removed legacy `Get-OSDCloudCoreDriverPacks` and legacy `Get-OSDCloudCatalogSurface` private core helpers.
- Removed legacy `Sync-InternetDateTime` helper.
- Removed standalone `Get-OSDCloudCache` markdown help page and aligned module help XML.

## 26.8.3.1 - August 3, 2026

### Added

- Added Microsoft Surface driver pack catalog entries for Surface Laptop 8 Intel, Surface Laptop 8 Snapdragon, and Surface Laptop 13in 1st Intel.
- Added the `add-surface-model` Copilot skill, Surface model template, and catalog validation guidance for maintaining `surface.json`.

### Changed

- Module version bumped to `26.8.3.1`.
- Renamed the Surface Laptop Snapdragon 13-inch catalog entry to Surface Laptop 13in 1st Snapdragon to align with Surface catalog naming.

### Removed

- Removed the legacy `surface.xml` driver pack snapshot now superseded by `surface.json`.

## 26.8.1.1 - August 1, 2026

### Changed

- Module version bumped to `26.8.1.1`.
- Updated `step-test-targetdisk` to keep the existing non-boot-disk filter in WinPE and include all local disks when running outside WinPE.
- Temporarily disabled `step-Save-WindowsDriver-MSUpdate` with a skip message while a Microsoft Update Catalog issue is being addressed.

## 26.7.29.1 - July 29, 2026

### Added

- Added WinpeStartup profiles for `Deploy-OSDCloud` and `Show-OSDCloudDeviceInfo`.

### Changed

- Module version bumped to `26.7.29.1`.
- Updated `Deploy-OSDCloud` help content and module help XML to document CLI usage through `Deploy-OSDCloud -CLI`, profile selection, force support, and workflow runtime parameters.
- Improved `Invoke-OSDCloudWifi` wireless adapter detection in WinPE by handling `Get-SmbClientNetworkInterface` failures and falling back to CIM-based adapter discovery when SMB networking is not yet initialized.
- Improved `Show-OSDCloudDeviceInfo` network adapter output filtering when adapter GUID values are missing.
- Updated the privacy policy with expanded disclosures for analytics payloads, local device data and logs, network operations, and external service interactions.

### Removed

- Removed `Deploy-OSDCloudCLI` from the exported module cmdlet surface; CLI deployments should now use `Deploy-OSDCloud -CLI`.
- Removed the standalone `Deploy-OSDCloudCLI` help page.

## 26.7.22.1 - July 22, 2026

### Added

- Added module-level `osdcloud.env` defaults for organization and deployment branch values.
- Added environment and profile support for pre-seeding deployment settings and overriding device and operating system selections.
- Added dynamic workflow runtime parameters generated from workflow operating system and task definitions.
- Added centralized download handling with curl validation, error handling, and improved warnings.
- Added `Sync-OSDCloudDateTime` error handling for internet time synchronization.
- Added `Get-DeploymentDiskObject` and reorganized disk-management helpers for deployment disk filtering and partition operations.
- Added Windows 11 25H2 operating system catalog build `26200.8873`.
- Added detailed documentation for disk-management and device-initialization functions, plus an ENV files guide.

### Changed

- Module version bumped to `26.7.22.1`.
- Updated `Deploy-OSDCloud` and `Deploy-OSDCloudCLI` to share workflow parameter discovery, support profile selection, and handle dynamic operating system, edition, activation, language, and task parameters.
- Updated deployment and device initialization to apply environment overrides for manufacturer, model, product, architecture, operating system, edition, activation, and language settings.
- Updated driver pack catalog retrieval to use the core driver pack function and module-relative catalog paths.
- Improved module path resolution, workflow parameter handling, download diagnostics, catalog loading messages, date/time synchronization, and deployment logging.
- Improved device initialization documentation and retained deployment architecture detection from collected device information.
- Updated the privacy policy with detailed deployment analytics, local device data and log handling, external service disclosures, and user choices.

### Removed

- Removed the superseded disk-management helper layout in favor of the reorganized disk implementation.

## 26.6.29.1 - June 29, 2026

### Changed

- Module version bumped to `26.6.29.1`.
- Refactored `Get-OSDCloudCatalogLenovo` by commenting out the redundant `HashMD5` grouping/sort pass when filtering the latest driver packs per model.

## 26.6.26.1 - June 26, 2026

### Changed

- Module version bumped to `26.6.26.1`.
- Renamed the generic driver pack catalog mapping from `default` to `generic` and updated catalog path references from `core\\driverpacks\\default.json` to `core\\driverpacks\\generic.json`.
- Standardized `Write-Host` output formatting across deployment, workflow, CLI, Wi-Fi startup, date/time sync, and driver-step scripts by removing redundant function-name prefixes from host messages.
- Improved `Initialize-OSDCloudDeploy` console output to include detected `OSDManufacturer`, `OSDModel`, `OSDProduct`, and selected driver pack name/URL details.
- Updated OEM catalog retrieval logging in Dell, HP, Lenovo, Panasonic, and Surface catalog functions to provide clearer host-level download/load/extract progress messages.
- Applied consistency and readability formatting updates in affected PowerShell scripts.

### Maintenance

- Updated catalog-update guidance and driver pack catalog update prompt content to align with the `generic` driver pack catalog naming.

## 26.6.25.2 - June 25, 2026

### Changed

- Module version bumped to `26.6.25.2`.
- `Get-OSDCloudCache` now supports a `Profiles` type that returns folders under `<DriveLetter>:\OSDCloud\Profiles`.

## 26.6.25.1 - June 25, 2026

### Added

- Added `Get-OSDCloudCoreOperatingSystems` and updated operating system retrieval flow to use core operating system records.

### Changed

- Module version bumped to `26.6.25.1`.
- Updated deployment operating system architecture filtering to align with the new core operating system retrieval path.
- Replaced references to `Get-MCTOperatingSystemsOSDCloud` with `Get-OSDCloudCoreOperatingSystems` and removed redundant related change-log code blocks.

## 26.6.23.1 - June 23, 2026

### Changed

- Module version bumped to `26.6.23.1`.

## 26.6.17.1 - June 17, 2026

### Added

- `Get-OSDCloudCache` cmdlet to enumerate OSDCloud cache content and volume metadata.
- `Deploy-OSDCloudCLI` cmdlet and `vNext` workflow support for CLI-based deployment flows.
- New Fluent `vNext` workflow UI updates, including Cloud Operating System download actions and Driver Pack cache presentation.

### Changed

- Module version bumped to `26.6.17.1`.
- Refactored deployment and workflow UX orchestration, including function naming and task alignment updates.
- Improved WinPE initialization behavior for USB drive-letter reassignment and disk handling reliability.
- Updated Microsoft and HP driver pack catalog handling and version extraction behavior.
- Simplified workflow task sequencing by removing redundant driver application steps.

### Maintenance

- Updated Microsoft Surface driver pack catalog snapshots.
- Increased driver pack catalog update workflow cadence.

## 26.6.12.1 - June 12, 2026

### Added

- OS catalog updated with Windows 11 25H2 build `26200.8653`.
- WinPE support added to reassign USB drive letters starting at `H:` to avoid drive-letter conflicts during deployment.
- Driver Folder selection and management support added to `MainWindow`, including dynamic panel visibility and selection handling.

### Changed

- Module version bumped to `26.6.12.1`.
- Driver folder path resolution and matching logic improved, including support for `.zip` and `.ps1` driver package inputs.
- Fluent workflow `MainWindow` layouts refined with local ISO support and improved navigation/content presentation.

## 26.6.3.1 - June 3, 2026

### Added

- Added comprehensive guides for deploying Windows 11 with OSDCloud.

### Changed

- Module version bumped to `26.6.3.1`.
- `MainWindow` layout and branding updated for improved navigation and content display.

## 26.5.24.1 - May 25, 2026

### Changed

- Module version bumped to `26.5.24.1`.
- Microsoft Surface driver pack catalog updated (`2026-05-25`).

## 26.5.22.1 - May 22, 2026

### Changed

- Module version bumped to `26.5.22.1`.
- `Start-OSDCloudExplorer`: full high-DPI display support.
  - `SetProcessDPIAware()` P/Invoke called before any window is created so the OS reports true physical pixels.
  - DPI scale factor derived from `Graphics.DpiX / 96` after `EnableVisualStyles`; form initial size, minimum size, toolbar padding, and address bar width all multiplied by the scale factor at runtime.
  - Icon helper functions (`New-DriveIcon`, `New-FolderIcon`, `New-ComputerIcon`, `New-UpIcon`, `New-FileIcon`) now accept a `$Size` parameter; each applies `ScaleTransform` and `InterpolationMode::HighQualityBicubic` to render crisp bitmaps at any DPI.
  - `ImageList.ImageSize` and per-icon `New-*` calls updated to pass the computed `$iconSize` (16 × dpiScale).
  - `Form.AutoScaleMode` set to `None` to prevent WinForms from double-scaling after the manual DPI adjustment.

## 26.5.20.1 - May 20, 2026

### Added

- `Get-OSDCloudCatalogSurface`: when `$global:OSDCloudDevice.OSDProduct` is set, live `UpdatePage` network requests are limited to the single matching catalog entry; all other entries return base JSON values, eliminating the full catalog scan during deployment.

### Changed

- Module version bumped to `26.5.20.1`.
- Microsoft Surface driver pack catalog updated with latest MSI versions for 18 models (all bumped to `26.04x` builds).

## 26.5.19.1 - May 19, 2026

### Added

- OS catalog updated with Windows 11 25H2 build 26200.8457 (compiled 2026-05-07).

### Changed

- Module version bumped to `26.5.19.1`.
- Dell driver pack catalog updated to version `2026.05.04` (dated 2026-05-15).
- HP driver pack catalog updated (DateReleased `2026-05-19`).
- Lenovo driver pack catalog refreshed from upstream `catalogv2.xml`.
- GitHub Actions catalog-update workflows (`update-catalog-dell.yaml`, `update-catalog-hp.yaml`, `update-catalog-lenovo.yaml`) changed to on-demand (`workflow_dispatch`) only — weekly cron schedule removed.
- `docs/workflows.md` simplified to only describe the `default` deployment channel.
- `publish-module.yaml` corrected to check out the current repository without a hardcoded `path`, `repository`, or `ref`; publish step switched to `shell: pwsh`; permissions tightened to `contents: read`.

## 26.4.27.1 - April 27, 2026

### Added

- Reference documentation for all 12 exported functions in `OSDCloud/docs/`:
  - New pages: `Invoke-WinpeStartup.md`, `Invoke-WinpeStartupManager.md`,
    `Show-WinpeStartupDevices.md`, `Show-WinpeStartupDeviceErrors.md`,
    `Show-WinpeStartupIpconfig.md`, `Show-WinpeStartupWifi.md`,
    `Update-WinpeStartupModule.md`
  - Updated existing pages to fill in blank `ProgressAction` descriptions,
    add `INPUTS`/`OUTPUTS`/`NOTES` sections, and cross-link related pages.
- Conceptual guides in `docs/`:
  - `getting-started.md` — installation, quick start, and cmdlet overview.
  - `winpe-startup.md` — WinpeStartup sequence, script hooks, USB profiles,
    and `InvokeXxxCommand` behaviour.
  - `psoptions.md` — two-layer `PSDefaultParameterValues` system with full
    key reference table and override examples.
  - `workflows.md` — deployment channels, the 39-step default task (grouped
    by phase), and skip-flag semantics.

### Changed

- `README.md` updated with a complete command table (all 12 exported cmdlets
  with aliases), a Guides section, and a Function reference table linking to
  all docs pages.
- `CONTRIBUTING.md` expanded with PowerShell coding conventions, WinPE guard
  rules, documentation requirements, workflow/task contribution guide,
  catalog update pointer, Pester testing guidance, and a PR checklist.
- `PRIVACY.md` updated with effective date, confirmed SHA-256 hashing
  algorithm for the device identifier, and clarified external service
  interactions.

## 26.4.17.1 - April 17, 2026

### Changed

- Updated OSDCloud OS catalog with Windows 11 25H2 build 26200.8246.

## 26.4.7.1 - April 7, 2026

### Added

- `Show-OSDCloudDeviceInfo` function for enhanced device information display (#59)
- GitHub Copilot instructions for catalog updates, workflow tasks, and driver pack updates (#58)

### Changed

- Updated Microsoft Surface device driver pack catalog versions and release dates (#57)
- Enhanced device info display and updated logging messages across core functions (#59)
- Refactored `Initialize-OSDCloudDevice` with improved device info collection (#59)
- Updated Dell driver pack catalog (DriverPackManifest version 2026.03.04)
- Updated HP driver pack catalog (HPClientDriverPackCatalog DateReleased 2026-04-06)
- Updated Lenovo driver pack catalog (catalogv2.xml version 1.0, 2026-04-07)

## 26.3.27.1 - March 27, 2026

### Changed

- Updated Dell driver pack catalog (DriverPackCatalog v2026.03.02, releaseID F3GCP)
- Updated HP driver pack catalog (HPClientDriverPackCatalog v2.00 A 1)
- Updated Lenovo driver pack catalog (catalogv2.xml v1.0)

## 26.3.23.1 - March 23, 2026

### Added

- Dev-device workflow with full WPF application structure and UI (#53)
- Enhanced clipboard functionality in MainWindow UI (#53)

### Changed

- Updated Microsoft driver pack catalog (#53)
- Changed verbose logging to host output for time synchronization (#50)
- Refactored MainWindow code across default, dev-alpha, dev-beta, and insiders workflows (#53)

## 26.3.12.1 - March 12, 2026

### Added

- Updated OSDCloud OS catalog with Windows 11 25H2 build 26200.8037.

## 26.3.4.1 - March 4, 2026

### Added

- Panasonic driver pack catalog support (#45)
- `Sync-InternetDateTime` function for time synchronization (#45)
- `step-Add-WindowsDriver-Disk` and `step-Export-WindowsDriver-OemWinPE` driver steps (#45)

### Changed

- Enhanced download process with validation and error handling (#46)
- Updated log copying mechanism for improved efficiency (#47)
- Renamed driver export steps to follow consistent `step-Add-WindowsDriver-*` and `step-Save-WindowsDriver-*` naming convention (#45)
- Enhanced logging across multiple workflow steps (#45)
- Updated HP, Lenovo, and default driver pack catalogs (#44)
- Reorganized WiFi and network connection modules (#44)
- Improved PE startup functions and UI handling in MainWindow (#44)

### Removed

- Deprecated `step-drivers-recast-winos.ps1` and `step-drivers-recast-winpe.ps1` (#45)
- Removed `Invoke-PEStartupOSK.ps1` (#44)

## 26.2.16.1 - February 16, 2026

### Added

- Windows 11 25H2 February 2026 OS catalog release (#39)
- OSDCloud by Recast branding (#37)
- `Invoke-OSDCloudDownloadFile` function for centralized download handling (#33)
- Curl availability check for downloads (#34)

### Changed

- Updated OSDCloud workflows and task names (#35, #34)
- Improved UI with adjusted column widths in MainWindow layout (#31)
- Updated driver pack management for Windows 11 (#43)
- Updated OS configurations (#38)

### Removed

- Deprecated tasks and unused workflow code (#38, #35)
- Redundant code changes sections (#30)
