# Layerless Bridge

A minimal, standalone bridge addon that displays cross-layer groups and players from **Layerless LFG** directly inside **LFG Forever**.

## What it does

- **Passive listener (`Listener.lua`):** Reads the same incoming `CHAT_MSG_ADDON` (`LLFG` v2) messages that Layerless LFG receives. Sends zero messages and leaves Layerless LFG untouched.
- **LFG Forever integration (`Bridge.lua`):** Adds an **All layers** (`+N`) checkbox in LFG Forever's bottom-left footer and merges cross-layer rows into LFG Forever's **Groups** and **Players** sections, labeled **`| Other layer`** in purple.
  - Never touches Blizzard's `C_LFGList` globals (no taint to Blizzard's Group Finder).
  - Keeps all native LFG Forever features on local rows.
  - Respects LFG Forever's selected category/activities and filters (player roles with unknown-role fail-open, classes, level range, group role filters, and playstyle).
  - Provides **Invite** (`+`), **Ask to Join** (bubble + checkmark), right-click menu (**Send Message**, **Group Invite** / **Suggest Invite**), and hover tooltips.
  - Lets you pick your ruleset (**PVP**, **PVE**, **RPPVP**, **RP**) and activate Layerless LFG right from LFG Forever's checkbox — no need to open Blizzard's Group Finder window.

## Usage

1. Enable **Layerless LFG**, **LFG Forever**, and **Layerless Bridge**.
2. Open LFG Forever (`/lfg`). If your ruleset isn't set yet, tick **All layers** at the bottom-left and pick it once; after that it auto-connects every login.
3. Search as usual in LFG Forever.

## Slash Commands

- `/layerlessbridge` — Show status.
- `/layerlessbridge settings` — Open/close the settings & info window (also opened by left-clicking the minimap icon).
- `/layerlessbridge minimap` — Show/hide the minimap icon.
- `/layerlessbridge on` / `/layerlessbridge off` — Toggle cross-layer rows in LFG Forever.
- `/layerlessbridge list` — Print all cached cross-layer listings.
