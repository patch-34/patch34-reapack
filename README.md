# Patch34 Scripts

**English** · [Русский](README_RU.md)

Lua ReaScripts and JSFX for REAPER — editing tools, workflow utilities, project navigation, and sound design experiments.

## About

**Patch34 Scripts** is a collection of Lua ReaScripts and JSFX for REAPER, developed by sound designer Aleksei Vorobev.

The collection includes tools for audio editing, timeline navigation, project organization, workflow automation, and experimental sound design.

Each tool is developed as an independent utility, with a focus on clear functionality, straightforward controls, and integration into everyday REAPER workflows.

**Author:** [Aleksei Vorobev / Patch34](https://github.com/patch-34)

## Installation

1. Install [ReaPack](https://reapack.com/) in REAPER.
2. Open **Extensions → ReaPack → Import repositories…** and add:

   `https://raw.githubusercontent.com/patch-34/patch34-reapack/main/index.xml`

3. Open **Extensions → ReaPack → Browse packages** and select the required script or JSFX.
4. Install and synchronize packages. The same interface provides updates.

## Packages

The `Scripts/` directory includes Delete Nearest Marker to Cursor, Duplicate Selected Items to Next Measure, Play 2s Before Next Marker or Region, Find and Recolor Glued Items, REAPER Timeline Screensaver, Region Time Counter Mini, Region Time Counter, ReaNotepad, and Podcast HTML/DOCX Script Viewer.

[Focus Blanket](https://github.com/patch-34/focus-blanket) has four independent packages. Choose **Focus Blanket** for the original still background or install **Focus Blanket - Rain**, **Focus Blanket - Sea** and **Focus Blanket - Fireflies** individually.

[patch34 Pre/Post](https://github.com/patch-34/pre-post) compares waveforms and loudness before and after one effect or the full track FX chain. It also compares successive loop passes. Install the script and run it from the Main action list.

The `Effects/` directory includes Raw Six, a six-voice JSFX signal generator. Its package also installs the associated track template.

[Bitreed Quartet — Pocket Garden](https://github.com/patch-34/bitreed-pocket-garden) includes four JSFX instruments (Synth, Bass, Keys, Drums), factory presets, drum samples, and a registration action.

[ZHEST (Battery)](https://github.com/patch-34/zhest) is an 8-bit JSFX synth in a tin can with three interchangeable lids and a battery that lasts three minutes of playing time. Pauses are free. [Play it in your browser](https://zhest.patch-34.chatgpt.site/?lang=en).

[You can say everything](https://github.com/patch-34/you-can-say-everything) plays occasional replies in your headphones while you record. Use regular track FX and **Record: input**. No script is required. [Grouping effects under Developers → Patch34](https://github.com/patch-34/you-can-say-everything#installation) is optional.

For usage instructions and licensing terms, see each tool's repository.

## Publishing

The index is generated automatically by `.github/workflows/reapack.yml` on pushes to `main`. Do not edit `index.xml` manually. After updating packages, confirm that the publishing workflow succeeds and that the resulting index contains the expected package versions.
