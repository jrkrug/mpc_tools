# Novation SL MkIII controller script for MPC

Use a **Novation SL MkIII** (49SL MkIII or 61SL MkIII) in **InControl mode** as a full Q-Link, 8×2 clip launcher, mixer, and transport controller for standalone **Akai MPC** hardware.

The script runs exclusively on **Port 2 (`SL MkIII InControl`, MIDI Channel 16)**, leaving **Port 1 (`SL MkIII MIDI`)** completely free for playing the keyboard, pitch/mod wheels, arp, and templates. Nothing on the MPC OS is patched or modified — MPC loads the signed Lua device script natively at startup.

## Requirements

- An MPC running **MPC OS 3.10.1** (tested on **MPC Live III**; other Gen2 MPCs on 3.10.1 should also work).
- **MPC 3 Pro Pack** (clip workflow) for the 8×2 clip launcher, scene controls, and scrolling track window. Without clip workflow enabled, Q-Links, screens, faders, track buttons, and transport still work.
- A **Novation SL MkIII** connected to the MPC's USB host port and switched to **InControl** mode.

## Quick Install

> **Important:** Do **not** unzip this onto an SD card or USB thumb drive — the MPC only loads user device scripts from its **internal** `MPC Documents/Devices/` folder. Also do **not** edit `slMkIII.lua` (or convert its line endings), or the checksum in `slMkIII.ini` will stop matching.

1. Download this folder and keep `slMkIII.ini` and `slMkIII.lua` together inside a folder named **`Novation SL MkIII`**.
2. Copy the **`Novation SL MkIII`** folder into your MPC's **internal** `MPC Documents/Devices/` folder using whichever method fits your MPC:

### Option A: USB Cable / Controller Mode (MPC Live III — easiest, no Wi-Fi/SSH)

1. Connect your MPC Live III to your computer via USB and switch the MPC into **Controller Mode**.
2. Open the MPC's internal drive on your computer and navigate to `MPC Documents/Devices/`.
3. Drag the **`Novation SL MkIII`** folder in so you have:
   ```text
   MPC Documents/Devices/Novation SL MkIII/slMkIII.ini
   MPC Documents/Devices/Novation SL MkIII/slMkIII.lua
   ```
4. Safely eject the drive and **restart the MPC**.

### Option B: Drag-and-Drop over Wi-Fi (Works on ALL MPCs — no command line)

1. On your MPC: **Menu → Preferences → Enhancements** → turn on **Enable Enhancements** and **Developer**.
2. Hold **SHIFT + MENU** and tap **Developer** (starts SSH/SFTP on your MPC's Wi-Fi IP with username `root` and **no password**).
3. Open an SFTP app on your computer (**WinSCP** on Windows, **Cyberduck** on Mac, or **FileZilla**) and connect:
   - **Protocol:** SFTP | **Host:** `<your MPC IP>` | **Port:** `22` | **User:** `root` | **Password:** *(leave blank)*
4. Drag the **`Novation SL MkIII`** folder into:
   - **MPC Live III (NVMe internal storage):** `/nvme/MPC Documents/Devices/`
   - **Other standalone MPCs (One+, Live II, X, Key 37/61):** `/storage/MPC Documents/Devices/`
5. **Restart the MPC**, then turn **Developer** back off in Preferences.

### Option C: Command Line (`ssh` / `scp`)

- **MPC Live III:**
  ```sh
  ssh root@<ip> 'mkdir -p "/nvme/MPC Documents/Devices/Novation SL MkIII"'
  scp slMkIII.ini slMkIII.lua "root@<ip>:/nvme/MPC Documents/Devices/Novation SL MkIII/"
  ```
- **Other standalone MPCs:**
  ```sh
  ssh root@<ip> 'mkdir -p "/storage/MPC Documents/Devices/Novation SL MkIII"'
  scp slMkIII.ini slMkIII.lua "root@<ip>:/storage/MPC Documents/Devices/Novation SL MkIII/"
  ```

### Step 3: Connect & Play

Plug your **Novation SL MkIII** into the MPC's USB host port and press **InControl**. All 5 screens, pads, fader LEDs, and track buttons will light up automatically, while Port 1 stays free for playing the keyboard.

## Controls

All controls operate in **InControl mode** on Port 2 (MIDI Channel 16).

| Control | Normal | With **Shift** held |
|---|---|---|
| **8 Rotary Knobs** (CC 21–28) | MPC **Q-Links** (1–8 or 9–16) with live names, values & dial arcs on screens 1–4 | Fine Q-Link adjustment |
| **Display Up / Down** (CC 81–82) | Page Q-Link banks (**Q-Links 1–8** ↔ **9–16**) | — |
| **16 RGB Pads** (notes 96–103, 112–119) | Select and launch clip in the **8×2** matrix window (empty slot stops that track) | Select clip without launching |
| **Scene 1 / Scene 2** (CC 83–84) | Trigger clip matrix rows 1 & 2 in view | **Shift + Scene 2:** Stop All Clips |
| **Scene Up / Down** (CC 85–86) | Scroll clip matrix window up / down by 1 scene | Bank up / down by 2 scenes |
| **8 Faders** (CC 41–48) | Track **Volume** for the 8 tracks in view | — |
| **8 Screen Soft Buttons** (CC 51–58) | **Select** tracks 1–8 in view (track names shown along screen bottom row) | All 8 buttons turn dim white & bottom row flips to MPC shortcuts:<br>**1:** `MAIN` · **2:** `MIXER` · **3:** `MATRIX` · **4:** `CLIP`<br>**5:** `EDIT` · **6:** `SOUNDS` · **7:** `UNDO` · **8:** `REDO` |
| **Track Left / Right** (CC 102–103) | Scroll 8-track window left / right by 1 track | Bank left / right by 8 tracks |
| **Grid / Options** (CC 89–90) | Mirror Track Left / Right (scroll 8-track window left / right by 1) | Bank left / right by 8 tracks |
| **16 Fader Buttons** (CC 59–66, 67–74) | **Layer 1 (default):** Row 1 = **Mute**, Row 2 = **Solo**<br>**Layer 2:** Row 1 = **Rec Arm**, Row 2 = **Stop Clips** | — |
| **Buttons Up / Down** (CC 87–88) | Switch 16 Fader Buttons between **Mute / Solo** (Up) and **Rec Arm / Stop Clips** (Down) | — |
| **Transport `<<` / `>>`** (CC 112–113) | Playhead **Bar Back / Bar Forward** | **Step Back / Step Forward** |
| **Transport Stop** (CC 114) | **Stop** sequencer | **Stop All Clips** |
| **Transport Play** (CC 115) | **Play from Start / Stop** (`TogglePlayStart`) | **Play / Stop** from current position (`TogglePlay`) |
| **Transport Loop** (CC 116) | Toggle **Loop** | Toggle **Metronome** (shown on 5th screen as `METRO ON`) |
| **Transport Record** (CC 117) | **Record** | **Record to Arrange** |

## Screens & Tempo-Synced LEDs

- **4 Left TFT Screens (cols 0–7):** Show live Q-Link parameter names (row 1), formatted values (row 2), track-colored knob arcs, and the 8 visible track names along the bottom row with the active track highlighted (flipping to `MAIN | MIXER | MATRIX | CLIP | EDIT | SOUNDS | UNDO | REDO` while **Shift** is held).
- **5th TFT Screen (col 8):** Displays the current track number & name, active Q-Link bank (`QL 1-8` / `QL 9-16`), `SHIFT` / `METRO ON` status, and active fader-button layer (`MUTE/SOLO` or `ARM /STOP`), plus temporary popup notifications when switching banks/modes or toggling the metronome.
- **Fader LEDs & Track Select Buttons:** Display each track's normalized RGB color smoothly dimmed by track volume (and dimmed further when muted). On the **currently selected track**, both the fader LED and Track Select button blink together between white and the volume-faded track color (holding on the live faded color while you drag that fader).
- **Clip Pads & Scenes:** Ready clips show true normalized RGB clip colors; **Playing / Recording / Overdubbing** pads pulse smoothly in green / red / orange; **Queued / Stopping** pads and queued scenes blink cleanly (8th-note for queued, 16th-note for queued-to-stop).
- **MPC Tempo Sync:** All blinking and pulsing across the SL MkIII tracks your MPC's live **BPM** (`mpc.project.BPM`), and locks directly to the MPC sequencer playhead beat (`960 PPQN`) whenever playback is running.
- **Leaving & re-entering InControl:** Switching the SL MkIII out to Templates/Sequencer and back to **InControl** automatically repaints all screens and LEDs.

## Troubleshooting

- **Screens/LEDs stay blank:** Verify both `slMkIII.ini` and `slMkIII.lua` are inside `MPC Documents/Devices/Novation SL MkIII/`, that `slMkIII.lua` has not been modified (including CRLF conversion), that the MPC was restarted after copying, and that the SL MkIII is in **InControl** mode.
- **Checking logs over SSH:**
  ```sh
  ssh root@<ip> 'journalctl -u acvs | grep slMkIII'
  ```
  A healthy load prints `slMkIII: script file loaded` followed by `slMkIII: ready (clipWorkflow=true, qlinks=16)`.

## Changing or Re-signing the Script

MPC validates `checksum=` in `slMkIII.ini` against the exact bytes of `slMkIII.lua` before loading it. If you edit `slMkIII.lua` (or need to re-sign for a future MPC firmware), keep `device.ini` beside `slMkIII.lua` and run `tools/sign_scripts.py` from `mpc_tools` with your legally obtained stock firmware image (see [tools/README.md](../../tools/README.md)):

```sh
python3 tools/sign_scripts.py --img MPC-3.10.1-Gen2-update.img "controllers/Novation SL MkIII"
```

## Uninstall

Delete the `Novation SL MkIII` folder from `MPC Documents/Devices/` and restart the MPC.

## Credits, Licence & Disclaimer

- **Licence:** MIT — see [LICENSE](../../LICENSE).
- Built on the device-script architecture, signing workflow (`tools/sign_scripts.py`), and `APC Mini mk2` reference patterns from **Dara Gallagher**'s [mpc_tools](https://github.com/daragallagher/mpc_tools) (MIT).
- Firmware checksum seed extraction method credited to **Eurikon**'s [plugin-manager-usb-for-open-mpc](https://github.com/Eurikon/plugin-manager-usb-for-open-mpc) (MIT).
- Novation SL MkIII InControl MIDI/SysEx protocol per Novation's official *SL MkIII Programmer's Reference Guide*.
- **Disclaimer:** Not affiliated with or endorsed by Akai Professional, inMusic Brands, Novation, or Focusrite. Akai, MPC, Novation, SL MkIII, and InControl are trademarks of their respective owners. Use at your own risk.
