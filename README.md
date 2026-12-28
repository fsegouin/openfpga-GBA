# GBATranslate for Analogue Pocket

A single-player version of [openfpga-GBA](https://github.com/mincer-ray/openfpga-GBA) by mincer_ray that can patch a cartridge in memory. There is no link cable support, games see an empty link port. It installs as `Cores/fsegouin.GBATranslate` next to the original core and shares its `Assets/` and `Saves/` folders.

From [MiSTer GBA core](https://github.com/MiSTer-devel/GBA_MiSTer) at the `accuracy` branch

## Features

- **Accuracy from MiSTer** - test scores now on par with spiritualized
- **Save States** - v1 core memories can be read by v2 but v2 memories are not compatible with v1 cores
- **Fast Forward + Audio (Bound to Y button)**
- **Button Turbo (Bound to X button)**
- **Cartridge Play** - load a cartridge from the pocket slot with all core features enabled. loading a memory does NOT overwrite cart save. only manual saves update the cart. Sleep/Wake for now does not work on physical carts.
- **Automatic RTC and Rumble** - no more force quirk toggle everything just works
- **Multiboot** - boot a multiboot program from SD with a cart in the slot, the cart save gets backed up first
- **Cartridge Patch** - patch the copy of a cartridge in memory from a file on SD, the cart itself is never changed
- **Filters**
- **Color correction** — GBA 2.2, GBA 1.6, NDS 1.6, VBA 1.4

## Accuracy

This is a port of the MiSTer accuracy branch and produces competitive scores in most GBA test suites

## Fast Forward

Fast forward is locked at 2x max speed. You can toggle fast forward button behavior (toggle or hold) in the pocket menu. You also toggle fast forward audio (chipmunk audio) enabled or disabled.

## RTC/Rumble/Romhacks

The core automatically detects RTC and Rumble on any game including romhacks.

## Color Correction

![The same Golden Sun scene with color correction off and with each of the four presets](assets/color-correction.gif)

## RTC and Save Compatibility

NEW (0.8.0 and above): RTC timestamp is now saved as an external .rtc file next to the .sav. This should increase save compatibility with other cores and emulators since the .sav now presents as correctly sized. Downgrade flow is included so on updating to a version of the core with the new feature, the core should correctly update your saves as well.

LEGACY (0.7.1 and below): When a game uses RTC (either detected automatically or forced on), the core appends RTC data to the end of the save file. This makes the save file larger than a standard GBA save. If you then try to load that save on a GBA core that doesn't support RTC, it will fail with an error because the save file size doesn't match what the core expects. To use the save on a non-RTC core, you would need to trim the extra RTC bytes from the end of the file to restore it to its original size.

>For saves you might be having issues with try the new online self help tool I have added here:
>
>https://www.peterdegenaro.com/pages/rtc-save-tool.html

For save files produced by older releases, the following tools might be able to help, but I have not tested them:
- [mGBA](https://mgba.io/) — The built-in Save Converter tool (Tools → Save Converter) can export saves with RTC data stripped. Requires mGBA v0.10.3 or later.
- [save-file-converter](https://github.com/euan-forrester/save-file-converter) — A web-based tool that can convert and resize save files across many retro formats.

## Multiboot

Put a multiboot program at `/Assets/gba/common/multiboot.mb` and turn on **Boot Multiboot File** in the core menu. The setting applies the next time the core is launched. This lets tools like Poke Transporter GB run with a cart in the slot, without a link cable transfer.

Insert the cart before choosing **Play Cartridge**. Every launch backs up the cart save to `/Saves/gba/common/cart-backups/` first. If the backup fails the loading text turns red with an X in place of the % and the program does not start. If this happens, create the `cart-backups` folder on the SD card and try again.

- **Reset Core** boots normally. Relaunch the core to run the program again.
- Only SRAM and Flash saves can be backed up, EEPROM carts are not supported.

## Cartridge Patch

Put a patch file at `/Assets/gba/common/cart_patch.bin` and choose **Play Cartridge**. If the file matches the game code and revision of the cart, the patched copy boots. Any other cart boots normally. Turn off **Cartridge Patch** in the core menu to boot unpatched, the setting applies the next time the core is launched.

If the game code and revision match but the cart data doesn't fit the patch, the loading text turns red with an X in place of the % and the game does not start. A launch that boots a multiboot file leaves the cart unpatched, also after **Reset Core**.

The game still saves to the cart as usual, and no backup is made. Only load memories made with the same patch file and setting.

The file is little endian, up to 16 MB, and is loaded as is at `0x09000000` (ROM offset `0x1000000`):

| Offset | Size | Contents |
| --- | --- | --- |
| `0x00` | 4 | `GPAT` |
| `0x04` | 4 | Game code, same as cart header `0xAC` |
| `0x08` | 2 | Format version, 1 |
| `0x0A` | 2 | Cart revision, same as cart header `0xBC` |
| `0x0C` | 2 | Record count, 0 to 60 |
| `0x0E` | 2 | 0 |
| `0x10` | 8 each | Records: ROM offset (4), original value (2), new value (2) |
| `0x200` | | Patch code and data |

Unused space before `0x200` is zero. Record offsets are even, ascending, and from `0x100` up to `0xFFFFFE`, any other order or offset stops the boot like a mismatch. A file under 512 bytes or with an invalid header is ignored. Memory past the end of the file is not cleared.

The file takes the place of the upper 16 MB of the ROM, so only carts up to 16 MB can be patched. Some Classic NES and Famicom Mini carts can't reach the patch data.

## Installation

1. Download a build
2. Copy the 3 folders `Cores/`, `Platforms/`, `Assets/`  to your SD card
   - **macOS users:** Note: macOS Finder replaces folders instead of merging them so do it all manually and be careful.
3. Place your ROMs and `gba_bios.bin` in `/Assets/gba/common/`

## Known Issues

- **Sleep/Wake does not work on physical carts** 
- **64MB Video carts do not work** you cant watch shrek, shrek 2, or shark tale =(

## Building from Source

Should be very easy

### Prerequisites

- Docker
- `raetro/quartus:21.1@sha256:817a783727492269d33aa98c903e8efc216e95d785ee76bfc8f426eddee98d0b` Docker image

### Build

```bash
./scripts/build.sh
```

## Credits

- **[mincer_ray/openfpga-GBA](https://github.com/mincer-ray/openfpga-GBA)**: the Pocket core this version is based on
- **[MiSTer GBA core](https://github.com/MiSTer-devel/GBA_MiSTer)** — original FPGA GBA implementation
- **[Analogue openFPGA](https://www.analogue.co/developer)** — platform framework and core template
- **[budude2/openfpga-GBC](https://github.com/budude2/openfpga-GBC)** — reference for MiSTer-to-Pocket porting patterns
- **[agg23](https://github.com/agg23)** — analogue-pocket-utils and reference SNES/NES Pocket cores

## License

GPL-2.0 — see [GBA_MiSTer LICENSE](https://github.com/MiSTer-devel/GBA_MiSTer/blob/master/LICENSE) for details.
