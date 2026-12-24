---
name: osdcloudwinpe-profile-json
description: "Create, edit, validate, or consume osdcloudwinpeprofile.json OSDCloud WinPE profiles. Use for Invoke-OSDCloudWinPE, osdcloudwinpe-profiles, info GUID identity, osdcloudBoot build requirements and modules, osdcloudWinPE phases, env, and osdcloudBootMenu settings. Keep Invoke-WinpeStartup and winpestartup.json legacy behavior separate."
---

# OSDCloud WinPE Profiles

Read the existing JSON before editing. The bundled PowerShell and Recovery
Environment profiles under `OSDCloudBoot\core\winpe-profiles` are the schema
examples. Do not execute stored commands during authoring or validation.

## Locations and identity

- Workspace user content: `C:\ProgramData\OSDCloudBoot\workspace\<WorkspaceName>\winpe-content\winpe-profiles\<id>\osdcloudwinpeprofile.json`. The old workspace `winpe\profiles` and `winpe-content\osdcloudwinpe-profiles` roots are not discovered or migrated.
- Bundled content: `{ModuleRoot}\core\winpe-profiles\<id>\osdcloudwinpeprofile.json`
  in OSDCloudBoot, OSDCloud, and OSD.
- Optional build-profile-local content: `osdcloudwinpe-profiles\<id>\osdcloudwinpeprofile.json`
  beside the build's `osdcloudboot.json`.
- Image/runtime content: `<drive>:\OSDCloud\winpe-profiles\<id>\osdcloudwinpeprofile.json`; old runtime roots are not searched or migrated.
- Menu order: the builder writes `<image>\OSDCloud\winpe-profiles\order.json`
  as `{"schemaVersion":1,"profiles":["<info.id>", ...]}` in Startup Menu order
  (saved as `Content.WinPEProfileOrder`). Invoke/Test-OSDCloudWinPE sort
  by drive root, then that order (case-insensitive GUIDs), then `info.name`;
  unlisted profiles follow by name, and a malformed file warns and is ignored.
- Only that exact filename in profile folders is discovered. Do not list legacy
  `winpestartup.json`, root-level JSON, or saved paths outside discovery roots.
- Each profile folder is named with the same GUID as `info.id`; `info.name` is
  the display name. Supply a nonempty name and a unique
  `[guid]::NewGuid().ToString()` ID. Preserve IDs on edits; generate a new ID
  and matching folder name when cloning.
- Runtime searches X: first, then C: through Z:, and ignores duplicate GUIDs.
  A malformed profile stops discovery rather than triggering default deployment.

## Schema version 1

| Section | Supported settings |
|---|---|
| `info` | `id` (GUID string), `name`, `author`, `description` |
| `env` | Map of environment variable names to strings; no secrets |
| `encryptedEnv` | Map of environment names to password-encrypted `OSDWS1:` string tokens |
| `password` | Optional `OSDWS1:` profile access token, not a plaintext password |
| `osdcloudBoot` | `requireWinPE`, `requireWinRE`, `requiresModule` (legacy `installModule`) |
| `osdcloudWinPE` | `enabled`, `onScreenKeyboard`, `showPnpDevices`, `showPnpErrors`, `wifi` (accepted but ignored; Wi-Fi connects before the OSDCloud WinPE opens), `ipConfig`, `installModule`, `updateModule`, `updateRequiresModule`, legacy `updateOSDCloud` and `installModules`, `startup`, `main`, `shutdown` |
| `osdcloudBootMenu` | `enabled`, `command` (`Invoke-OSDCloudWinPE`), `parameters` object |

- Keep native JSON types: `schemaVersion: 1`, booleans, string arrays, and objects.
  The retired `bootImage`, `winpeStartup`, `osdcloud`, and `osdcloudMenu` sections
  are not accepted in this format.
- `osdcloudBoot.requireWinRE` requires a Windows RE source; `requireWinPE`
  requires an ADK Windows PE source. Both cannot be true. Omitted or false
  requirements allow either source. These gates apply to UI selections and builds.
- `osdcloudBoot.requiresModule` is an array of the modules the profile requires;
  the builder adds each enabled entry to WinPE. Entries may be module name strings
  or `{ "name": "Module", "version": "1.2.3", "source": "PSGallery", "enabled": true }`.
  Version and source are optional; `source` is `PSGallery` (default) or `Local`,
  and any other value is a repository name. Disabled entries are skipped. The
  legacy name `installModule` is still accepted; both lists merge by name and
  `requiresModule` wins. The runtime validates these entries but does not act on them.
- `osdcloudBoot.buildPacks` and `osdcloudBoot.importPacks` were removed with
  BootPacks. Profiles containing either property are rejected; delete it.
- `osdcloudWinPE.installModule` lists modules to install from the PowerShell
  Gallery at startup only when no version is installed (an installed or pinned
  module is left as it is). `osdcloudWinPE.updateModule` lists modules to install
  or update to the latest version at startup. A name in both is only updated.
  The legacy `installModules` merges into `updateModule`.
- OSDCloud is updated by listing `OSDCloud` in `updateModule`. The legacy
  `updateOSDCloud` is still accepted: `true` adds OSDCloud, `false` leaves it out.
  When it is omitted, a legacy profile (no `updateModule`) still updates OSDCloud,
  and a current profile updates it only when listed. The converter emits
  `UpdateModule` and `SkipUpdateOSDCloud`, so OSDCloud is updated at most once.
  New profiles should use `updateModule` and omit `updateOSDCloud`.
- `osdcloudWinPE.updateRequiresModule: true` adds the profile's required modules
  (`osdcloudBoot.requiresModule` and the legacy `installModule`) to
  `UpdateModule`: enabled PowerShell Gallery entries without a pinned version.
  OSDCloud (its own setting), Local and repository modules are not updated,
  because the update comes from the PowerShell Gallery.
- Each `startup`/`main`/`shutdown` object accepts `enabled`, `commands` (string
  array), `noExit`, and `errorAction` (`Continue` or `Stop`). Commands for each
  phase execute in one child Windows PowerShell process. URLs are supported.
- Add deployment commands directly to `osdcloudWinPE.main.commands`.
  Import OSDCloud explicitly in that command list when needed.
- An omitted startup enable flag defaults to enabled. `enabled: false` disables
  the checks, module updates, and startup command stages; explicitly enabled
  deployment/menu commands still apply. Disabled command stages clear commands.
- Enabled `osdcloudBootMenu` commands append to the main phase. Parameter values
  are strings, numbers, or booleans; true becomes a
  switch, false is omitted, and strings are quoted literally. Enabling a menu
  command re-enters the menu, so leave it disabled unless that is intended.
- `env` overrides process environment values. `info.name`/`info.author` supply
  `OSDCLOUDWINPE_PROFILE`/`OSDCLOUDBOOT_AUTHOR` defaults, which explicit env
  values override. Licensed selected-profile `.env` assets apply afterwards.
- Explicit caller parameters override profile settings, which override module
  defaults with the `Invoke-OSDCloudWinPE:` prefix.
- `password` encrypts the exact marker `OSDCloudWinPE profile access` using
  `Protect-OSDCloudWinPEProfileString`; it is not bound to `info.id`, so clones preserve
  their password. Validate without prompting/decrypting; return the token as
  metadata, never a command parameter or environment setting.
- The builder's profile overflow menu provides read-only View and Clone for all
  profiles, Rename and VS Code editing for OSDeployCore profiles, and Set/Clear
  Password for editable profiles. Setting a built-in profile's password first
  clones it into OSDeployCore.
- Runtime verifies `password` after every selection, including auto-selection,
  before selected-profile assets, encryptedEnv unlock, or commands. WPF uses
  masked PasswordBox input; `-CLI` uses a masked console prompt. Incorrect input
  retries; cancellation stops without deployment fallback. `-ProfilePassword`
  accepts an independently owned SecureString for automation, failing without
  retry on an incorrect supplied password. This does not unlock encryptedEnv.
  The gate does not encrypt profile JSON or resist modified boot-media code.
- `encryptedEnv` tokens come from `Protect-OSDCloudWinPEProfileString` in the standalone
  OSDCloud WinPE module. Use one shared password, never store it in JSON, and reject
  case-insensitive duplicate names or collisions with `env`. Validation/conversion
  must not prompt or decrypt. Rebuild media with the updated runtime.
- After profile selection, OSDCloud WinPE prompts with masked console input and retries
  authentication failures; empty input or Ctrl+C cancels the profile. All values
  unlock before assignment. Unlocked process variables override selected-profile
  `.env` entries before profile Pack scripts and child phases run; previous values
  are restored when OSDCloud WinPE exits. Children retain inherited values. Build-level
  initialization before profile selection is not gated by this password.

## Lifecycle and validation

The standalone runtime is bundled at `OSDCloud\core\modules\OSDCloudWinPE`.
Import its manifest explicitly on a technician host; Invoke/Test commands are
not exported by OSDCloud. OSDCloudBoot stages the complete folder as a top-level
Windows PowerShell module and explicitly imports it in standard startnet.cmd.
Do not add OSDCloudWinPE to `requiresModule` entries.
Profile child sessions import OSDCloud WinPE automatically. OSDCloud commands should
import OSDCloud explicitly.
Keep bundled examples mirrored in the runtime's `core\winpe-profiles`,
OSDCloud's `core\winpe-profiles`, and OSDCloudBoot's matching folders.

The builder copies profiles to the image's `OSDCloud\winpe-profiles`;
it does not render `winpestartup.json`. Standard startnet.cmd launches
`Invoke-OSDCloudWinPE`. Zero profiles runs `Deploy-OSDCloud` after startup
checks; one auto-selects; multiple show a window (or `-CLI` prompt). Cancellation
or invalid selected JSON stops execution without starting deployment.

Dot-source `Assert-OSDCloudWinPEProfile.ps1` and
`ConvertFrom-OSDCloudWinPEProfile.ps1` from the owning module's `private`
directory, then validate with `Assert-OSDCloudWinPEProfile -Path <file>`.
Conversion returns settings without executing commands. The helper sources in
OSDCloudBoot and `OSDCloud\core\modules\OSDCloudWinPE` are mirrored to support independent module deployment;
keep their schema and conversion behavior aligned and test on PowerShell 5.1.

`Invoke-WinpeStartup`, `core\winpestartup-profiles`, and the flat
`winpestartup.json` format are legacy and must not be modified as part of this
schema. Use the legacy profile skill only for explicitly legacy requests.
