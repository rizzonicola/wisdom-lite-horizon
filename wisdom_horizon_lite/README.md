# Wisdom Shaders V3 — Horizon port

An unofficial port of **Wisdom Shaders V3 (Build 3300)** by bobcao3
(https://github.com/bobcao3/Wisdom-Shaders) to the Horizon client's own shader API
(schema 1, API 0.2). Wisdom Shaders is licensed under the Apache License 2.0
(LICENSE.txt); so is this port. Not an official Wisdom Shaders release.

Ported to Horizon by tomasmendes01 (in-game name: **iLoong**). Version 1.4.0 moves
the port to shader API 0.2 and adds compatibility with the Omega mod (below);
those changes are by Nicola Rizzo.

## What was ported (translated from GLSL to WGSL)

- `calcCommons`: the sunrise / noon / sunset / midnight sun and ambient colours, the
  transition shadow fade and the cloud coverage.
- `Lighting.glsl.frag`: the lightmap falloff and simulated GI, Oren-Nayar diffuse, GGX
  specular with Schlick-roughness Fresnel, the subsurface term for plants, and the
  jittered 3x3 shadow kernel.
- `Atomosphere.glsl.frag`: `calc_atmosphere`, `calc_clouds` (2D clouds), the sun and
  moon discs, and the height fog of composite3.
- `Utilities.glsl.frag`: the exposure curve and the AgX tonemap with its LUT (and the
  ACES fallback).
- Waving foliage, bloom and the vignette.

## What changed

- Horizon has no deferred G-buffers: the lighting runs per surface in the material
  stage, and the fog and sky are drawn there and in the sky stage.
- Shadows use Horizon's shadow map and comparison sampler (PCF) instead of Wisdom's
  variance shadow maps; water and stained glass tint the light through
  `shadow_color`.
- Vanilla's face shading is taken out of the vertex colour (Wisdom runs with
  `oldLighting=false`).
- The cloud coverage uses its average instead of following the moon phase; the
  exposure has no scene-average term; there is no SSAO, SSR, volumetric clouds,
  god rays, caustics or TAA (Horizon can't do TAA; FXAA instead).
- Water: refraction, depth colour, mirror reflections and a sun glint, written for
  Horizon's translucent pass.
- At the render-distance edge the terrain fades into the sky, and vanilla's fog is
  kept under water, in lava, while blind and outside the Overworld.

The **Lite** pack follows Wisdom's LITE profile: a smaller shadow map, single-tap
shadows, no cloud shadows, no water mirror, no bloom and no FXAA.

## Changes since 1.1.0

- Night: the sky and fog no longer turn black when rain hides the stars, rain streaks stay faint
  in the dark, and a "Night brightness" option raises the moonlight and night ambient light
  (3x Wisdom's by default).
- Rain: lighter fog in the rain ("Rain fog", 0.5 by default; 1 is Wisdom's), the water gets the
  same fog as the land, and the sun's glint on water fades under rain clouds.
- Water: its top stays flat (the waves are in the normals, as in Wisdom), and the mirror Horizon
  draws with vanilla's light is brought to this pack's light.
- Mobs, items and chests are lit by the same light as the terrain, per surface
  ("Light mobs and chests"). Particles and glowing eyes keep vanilla's light.
- Held light sources light the terrain when Horizon's Dynamic lights extra is on, coloured by the
  manifest's [[lights]].
- Glowing blocks show their own colour instead of burning out to white at night ("Glowing
  blocks"), with extra bloom around them in the full pack ("Glow bloom").
- The far edge of the loaded terrain blends into the sky ("Horizon haze"), which hides the band a
  server's shorter view distance leaves.


## Changes in 1.4.0

Horizon retired shader API 0.1 in November 2026 and refuses 0.1 packs
(`needs shader API 0.1; this Horizon serves 0.2`), which is why 1.3.7 no longer
loads. This version is the same pack on API 0.2:

- **Linear light.** Every colour a stage reads or returns is linear light in
  0.2. Wisdom's look was built in display space with its own HDR lighting and
  tonemap, so the pack converts at its borders (inputs encoded to display
  values, results decoded back), as Daybreak does. The HDR lighting, exposure
  and AgX/ACES tonemap in between are unchanged, so the look is Wisdom's.
- **Entities are lit per surface.** API 0.2 has an entity stage, so mobs,
  block entities, items and the hand now get Wisdom's light directly, with
  shadows, instead of the post-pass relighting by one frame-wide ratio (and
  its water mark and diagnostic view), which is gone. Three post passes fewer.
  Particles and surfaces that glow by themselves (spider eyes, a blaze) keep
  vanilla's light, with the same fog as the terrain. The hand is drawn into
  the scene (`hand = "scene"`), so it takes the colour grade and underwater
  tint with everything else.
- **Omega mod compatibility** ("Omega mod compatibility", on by default).
  Omega's gamma boost writes the renderer's gamma, which a pack that lights
  the world itself never sees, so the boost used to brighten only what
  Horizon draws with vanilla's light. Omega 1.1.4 publishes its state in
  `frame.mods[0]` (level as a factor, uniform-at-maximum flag, NoFog and
  fluids flags, a magic number), claiming the slot only while active and
  only when it is empty or already Omega's; this pack reads it and lifts its
  own lighting with the boost (anchored on the Brightness option Omega's
  factor replaces, so even 100% lifts when Brightness is below 1), blends to
  each surface's own colour at the top levels so 1500% is uniform and
  torches and shadows no longer contrast with it, and drops Wisdom's fog,
  the render-distance haze and vanilla's atmospheric fog while Omega's
  NoFog is on (fluid fog too, with Omega's fluids option). Without Omega,
  or with the option off, nothing changes. Older Omega versions do not
  publish the slot, so the pack simply does not follow them.
- **Shadow options.** Shadows can be turned off (no shadow pass at all) and
  the map's size and distance chosen, as in Daybreak; the defaults are the
  Lite profile's 1024 texels over 64 blocks.
- Current plant sprites wave (dry grass, bush, firefly bush, eyeblossoms,
  sweet berry bush), tall plants bend as one stem, vines sway as a whole,
  and copper torches, copper lanterns, verdant and pearlescent froglights
  and fireflies give coloured held light. Blindness, darkness and a boss's
  fog now replace Wisdom's fog instead of stacking with it.
- `[material] fog = false` became `[frame] fog = "pack"`, `input.tint` became
  `shaded_tint`, and the water's top face is told by its normal instead of
  `input.face`, so starting the pack does not make the world load again.

Install: put `wisdom_horizon_lite-1.4.0.hshader` in `shaderpacks/` beside
`options.txt` and pick it under Options > Video Settings > Shaders > Shader
Packs. It keeps the 1.3.7 pack id, so your saved options carry over.

## Credits and licences

Wisdom Shaders V3 is by bobcao3, Apache License 2.0 (LICENSE.txt); the Horizon
port is by tomasmendes01 (iLoong), and the 1.4.0 changes above are by Nicola
Rizzo. The shadow options' shape and the current plant sprite lists follow
Daybreak by hildlabs (https://github.com/hildlabs/horizon-shaders), used as
the API 0.2 reference for this update; Daybreak is MIT-licensed:

> MIT License
>
> Copyright (c) 2026 hildlabs
>
> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in
> all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.
