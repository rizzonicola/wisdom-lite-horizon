# Wisdom Shaders V3 — Horizon port

An unofficial port of **Wisdom Shaders V3 (Build 3300)** by bobcao3
(https://github.com/bobcao3/Wisdom-Shaders) to the [Horizon](https://playhorizon.dev) client's
own shader API (WGSL, schema 1). Licensed under the Apache License 2.0, like the original.

Ported to Horizon by tomasmendes01 (in-game name: **iLoong**).

This repository is a fork of
[tomasmendes01/wisdom-horizon](https://github.com/tomasmendes01/wisdom-horizon), which stopped
at version 1.3.7 on shader API 0.1. Horizon retired API 0.1, so those packs no longer load on
current builds. The fork updates the **Lite** pack to shader API 0.2 and keeps it working with
current Horizon. Only the Lite pack is kept here: the full pack (`wisdom_horizon`) was not
updated and is not carried in this fork; it remains in the upstream repository, still on
shader API 0.1.

- `wisdom_horizon_lite/`: Wisdom's LITE profile (registry id `wisdom_horizon_lite`), updated
  to version **1.4.0 on shader API 0.2** in this fork.

## What the fork changes (Lite 1.4.0)

- Ported from shader API 0.1 to **API 0.2**: colours are converted at the pack's edges, so
  Wisdom's HDR lighting, exposure and AgX/ACES tonemap keep their look in API 0.2's linear
  light. The pack id is unchanged, so saved options carry over.
- Mobs, block entities, items and the first-person hand are lit by the pack itself through
  API 0.2's entity stage, with the same lighting as the terrain. The old post-pass relighting
  machinery (frame-wide light ratio, water mark in the colour's low bits, diagnostic view) is
  gone, along with its extra passes.
- **Omega compatibility**: the pack follows the
  [Omega](https://github.com/rizzonicola/omega) mod's gamma boost and NoFog, which Omega
  publishes to shader packs in `frame.mods[0]`. Below maximum the scene lifts gradually and
  keeps its shading; at 1500% every surface takes its own colour at a uniform brightness, so
  torches and shadows no longer contrast with the boost. Omega's NoFog also drops this pack's
  height fog, horizon haze and vanilla atmospheric fog (fluid fog only with Omega's fluids
  option). Without Omega, or with the pack's "Omega mod compatibility" option off, nothing
  changes.
- Shadow options (on/off, detail, range) with the Lite defaults unchanged, coloured lights
  for copper torches and lanterns, verdant and pearlescent froglights and fireflies, and
  current plant sprites.
- Optimisations with no look change: the Omega state is derived once per stage invocation,
  redundant colour-conversion powers are removed algebraically, and work whose blend is
  exactly zero (hand mask, sky and fog tonemaps, coloured light, shadow fetches) is skipped.

The folder is the pack as Horizon reads it. Zip its contents (`horizon-shaders.toml` at the
root) as a `.hshader`, or drop the folder into `shaderpacks/`. Its README lists what was
ported and what changed from the original.

## Compatibility

Unlike a native mod, a shader pack is not pinned to one Horizon build: the manifest names the
shader API line it is written for (`api = "0.2"`), and every Horizon build serving that line
loads it. API 0.2 is final: additions and fixes land in 0.2, and a breaking change only comes
with a new line (0.3) after a deprecation period while the game still serves 0.2. So there is
no per-Nightly update to automate; the pack needs a manual port only if and when Horizon moves
to a new API line, as it did from 0.1 to 0.2.
