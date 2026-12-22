# ZHEST · ЖЕСТЬ

**An 8-bit synth in a tin can for REAPER.** Runs for three minutes. Two if you spend a minute deciding what to play.

[Play it in your browser](https://zhest.patch-34.chatgpt.site/?lang=en) · [Download 1.2.4](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/downloads/ZHEST_1.2.4.zip) · [ReaPack](#reapack) · [Русский](README_RU.md)

<a href="https://zhest.patch-34.chatgpt.site/?lang=en"><img src="media/board.png" width="680" alt="ZHEST in its Board case. The little yellow button recharges it."></a>

The battery drains even in silence. Below 30%, the pitch starts to wander. At zero, the synth goes quiet and the little button flashes. Press it any time to restore a full charge. If you catch it in time, a held note slides back into tune. Otherwise, play the note again.

**You can't turn the battery off.** Each instance saves its own charge with the project. Offline rendering also uses battery power.

## First aid

- Hold the **red button** to bend the sound down an octave and make it stutter. Use the mod wheel (CC1) or automate **Manual glitch** to record it.
- On the board above, the top switch changes the waveform. Bottom left cycles arpeggios, bottom right changes bit depth. Drag the big knob for volume and the small one for release.
- Click the bent corner and then the name beside **CASE** to swap lids. All three sound the same. The recharge button moves.

<p><img src="media/radio.png" width="48%" alt="Radio lid with the recharge button beside the meter"> <img src="media/tape.png" width="48%" alt="Tape lid with the recharge button below the red one"></p>

## ReaPack

1. If you already have Bitreed from Patch34, run **Extensions → ReaPack → Synchronize packages**. Otherwise, install [ReaPack](https://reapack.com/) and paste this URL into **Extensions → ReaPack → Import repositories**.

   ```text
   https://raw.githubusercontent.com/patch-34/patch34-reapack/main/index.xml
   ```

2. Open **Browse packages**, search for **ZHEST**, select **Install** and click **Apply**. The package includes the synth and all three lids.
3. Restart REAPER, search for **ZHEST (Battery)** in FX and send it MIDI.

## Manual installation

Extract [ZHEST 1.2.4](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/downloads/ZHEST_1.2.4.zip). In REAPER, open **Options → Show REAPER resource path in explorer/finder**. Copy the entire `ZHEST` folder into `Effects` and restart REAPER.

Choose one installation method. If you already use the manual version in a project, keep its path intact. Back up the project before changing how you install it.

## Two experiments

**Sprat** puts five cans in a band. **Low Battery** starts at 9%. Press Play and try to save the last note. To capture the moment you recharge it, record the track output live.

| Installation | Sprat | Low Battery |
| --- | --- | --- |
| ReaPack | [Sprat.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/ReaPack_Demos/Sprat.RPP) | [Low_Battery.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/ReaPack_Demos/Low_Battery.RPP) |
| Manual ZIP | [Sprat.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/Manual_Demos/Sprat.RPP) | [Low_Battery.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/Manual_Demos/Low_Battery.RPP) |

The two installations use different paths. The ZIP contains the manual projects.

[Controls and battery guide](Guides/Guide_EN.txt) · [Руководство](Guides/Guide_RU.txt) · [Patch34](https://github.com/patch-34)
