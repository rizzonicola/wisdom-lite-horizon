// Wisdom Shaders V3 (Build 3300) by bobcao3, ported to Horizon's shader API (WGSL).
// Licensed under the Apache License 2.0 (LICENSE.txt). Modified: translated from GLSL,
// restructured into Horizon's stages, moved to shader API 0.2 and made compatible with
// the Omega mod; see README.md for the full list of changes.
//
// API 0.2 colours are linear light. Wisdom's look was built in display space with its
// own HDR lighting and tonemap, so this pack converts at its borders, as Daybreak
// does: stage inputs are encoded to display values where Wisdom expects them, and
// stage results are decoded back to linear light on the way out. The HDR lighting
// in between is unchanged.
//
// Shared by every stage: Wisdom's time-of-day colours (calcCommons), its noise, the
// atmosphere and 2D clouds, the exposure and the AgX / ACES tonemap.

override exposure_mul: f32 = 1.0;
override agx_tonemap: bool = true;
// Horizon port option: how much the moonlight and the night's ambient light are raised over
// Wisdom's own (1), which many found too dark to play in.
override night_brightness: f32 = 3.0;
// Follow the Omega mod (below) when it is installed.
override omega_compat: bool = true;

const PI: f32 = 3.14159265;
const TAU: f32 = 6.2831853;

// [[materials]] ids from horizon-shaders.toml.
const MAT_LEAVES: u32 = 1u;
const MAT_PLANT: u32 = 2u;
const MAT_TALL_LOWER: u32 = 3u;
const MAT_TALL_UPPER: u32 = 4u;
const MAT_VINE: u32 = 5u;

const SKY_RGB: vec3<f32> = vec3<f32>(0.1502, 0.4056, 1.0);
const EXPOSURE: f32 = 1.4;
const OCTAVE_C: mat2x2<f32> = mat2x2<f32>(1.4, 1.2, -1.2, 1.4);

struct Commons {
    sun: vec3<f32>,
    ambient: vec3<f32>,
    ext_shadow: f32,
    cloud_coverage: f32,
}

fn luma(c: vec3<f32>) -> f32 {
    return dot(c, frame.luminance);
}

fn luminance(c: vec3<f32>) -> f32 {
    return luma(c);
}

fn bad_weather() -> f32 {
    return max(frame.rain, frame.thunder);
}

fn to_linear(c: vec3<f32>) -> vec3<f32> {
    return pow(max(c, vec3<f32>(0.0)), vec3<f32>(2.2));
}

fn to_display(c: vec3<f32>) -> vec3<f32> {
    return pow(max(c, vec3<f32>(0.0)), vec3<f32>(1.0 / 2.2));
}

// --- Omega mod compatibility ---------------------------------------------------
//
// Omega (github.com/rizzonicola/omega) is a native mod whose gamma boost writes
// the renderer's gamma. A shader pack never sees that value: `frame.brightness`
// is the Brightness option, and a pack that lights terrain itself ignores the
// vanilla lightmap the boost acts on, so without this the boost would brighten
// only what Horizon draws with vanilla's light. Omega therefore publishes its
// state each frame in `frame.mods[0]` (the native-mod shader-params channel):
// x the gamma level as a factor (1.0 to 15.0, 0 while off), y 1 at maximum
// (uniform light), z a NoFog bitmask (1 NoFog on, 2 its fluids option on), w a
// magic number that says the slot is Omega's and not another mod's. Omega only
// claims the slot while the boost or NoFog is active, and only when it is empty
// or already Omega's, so it does not overwrite another native mod's values.
const OMEGA_MAGIC: f32 = 7913.0;

// Omega's state for one stage invocation, derived once from the slot: how
// far the boost has come (`amount`, 0 where Omega's factor equals the
// player's own Brightness option and 1 at 1500%, on a log scale so the
// middle levels lift the scene the way vanilla's gamma extrapolation does),
// the plain brightness multiplier for things with no albedo of their own
// (rain streaks; about 1.7 at 300% with Brightness at 1), how far toward
// uniform own-colour light it has come (Omega is only truly uniform at
// maximum, its y flag, and the graduated levels keep their torch and shadow
// contrast, so the blend stays small until the top levels and reaches
// exactly 1 only when Omega says uniform), and the NoFog flags. Anchoring
// `amount` on `frame.brightness` matters: Omega writes its factor over the
// Brightness option, so at 100% with Brightness at 0.5 the vanilla lightmap
// already brightens and this pack must lift too, or toggling Omega would
// move only what Horizon draws with vanilla's light.
struct Omega {
    amount: f32,
    mul: f32,
    uniform_blend: f32,
    nofog: bool,
    fluids: bool,
}

fn omega() -> Omega {
    var o = Omega(0.0, 1.0, 0.0, false, false);
    if !omega_compat {
        return o;
    }
    let m = frame.mods[0];
    if abs(m.w - OMEGA_MAGIC) > 0.5 {
        return o;
    }
    let flags = i32(m.z);
    o.nofog = (flags & 1) != 0;
    o.fluids = (flags & 2) != 0;
    // `!(factor >= 1.0)` also rejects a NaN factor from a spoofed slot, so
    // hostile values in the shared channel cannot propagate NaN colours.
    if !(m.x >= 1.0) {
        return o;
    }
    let base = clamp(frame.brightness, 0.05, 1.0);
    o.amount = clamp(log(min(m.x, 15.0) / base) / log(15.0 / base), 0.0, 1.0);
    if o.amount > 0.0 {
        o.mul = 1.0 + (pow(15.0, o.amount) - 1.0) * 0.35;
    }
    o.uniform_blend = select(smoothstep(0.75, 0.98, o.amount) * 0.75, 1.0, m.y > 0.5);
    return o;
}

// Wisdom's HDR colour under Omega's boost. Below maximum the scene is lifted
// and its shading kept, like vanilla's graduated gamma; toward maximum it
// blends to the surface's own colour at a fixed brightness, so at 1500% every
// block is uniformly lit and torches, lanterns and shadows no longer contrast
// with the boost, as Omega's uniform lightmap does without a pack. `albedo` is
// the surface's linear albedo, `exposure` this frame's exposure, so the
// uniform colour survives the tonemap as the glowing blocks' own colour does.
fn omega_lift(hdr: vec3<f32>, albedo: vec3<f32>, exposure: f32, o: Omega) -> vec3<f32> {
    if o.amount <= 0.0 {
        return hdr;
    }
    let lifted = hdr * o.mul;
    let uniform = albedo * (1.6 / max(exposure, 0.01));
    return mix(lifted, uniform, o.uniform_blend);
}

fn in_overworld() -> bool {
    return frame.dimension == 0;
}

// calcCommons: the sun and ambient colours, blended by the time of day (Wisdom's
// worldTime and Horizon's day_time share their origin: 0 is sunrise).
fn commons() -> Commons {
    let t = fract(frame.day_time) * 24000.0;
    let sunrise = (clamp(t, 23000.0, 24000.0) - 23000.0) / 1000.0 + (1.0 - clamp(t, 0.0, 2000.0) / 2000.0);
    let noon = clamp(t, 0.0, 2000.0) / 2000.0 - (clamp(t, 10000.0, 12000.0) - 10000.0) / 2000.0;
    let sunset = (clamp(t, 10000.0, 12000.0) - 10000.0) / 2000.0 - (clamp(t, 12500.0, 12750.0) - 12500.0) / 250.0;
    let midnight = (clamp(t, 12500.0, 12750.0) - 12500.0) / 250.0 - (clamp(t, 23000.0, 24000.0) - 23000.0) / 1000.0;

    // Wisdom varies the coverage with the moon phase (0.1 to 0.4); its middle here.
    let coverage = mix(0.25, 0.7, max(frame.rain, frame.wetness));

    var sun = vec3<f32>(0.9243, 0.4, 0.0913) * 2.22 * sunrise
        + vec3<f32>(1.2311, 1.0, 0.8286) * 3.3 * noon
        + vec3<f32>(0.9943, 0.419, 0.0945) * 2.6 * sunset
        + vec3<f32>(0.34, 0.5, 0.6) * 0.2 * night_brightness * midnight;
    sun *= 1.0 - coverage;

    let ext = clamp((t - 12350.0) / 100.0, 0.0, 1.0) - clamp((t - 13050.0) / 100.0, 0.0, 1.0)
        + clamp((t - 22800.0) / 200.0, 0.0, 1.0) - clamp((t - 23400.0) / 200.0, 0.0, 1.0);

    var ambient = vec3<f32>(0.543, 0.772, 0.786) * 0.27 * sunrise
        + vec3<f32>(0.686, 0.702, 0.73) * 0.34 * noon
        + vec3<f32>(0.543, 0.772, 0.747) * 0.26 * sunset
        + vec3<f32>(0.06, 0.088, 0.117) * 0.1 * night_brightness * midnight;

    // The Nether and the End have no sun; a flat light of their own colour instead.
    if frame.dimension == -1 {
        sun = vec3<f32>(0.0);
        ambient = vec3<f32>(0.32, 0.17, 0.11);
    } else if frame.dimension == 1 {
        sun = vec3<f32>(0.0);
        ambient = vec3<f32>(0.20, 0.17, 0.28);
    }
    return Commons(sun, ambient, clamp(ext, 0.0, 1.0), coverage);
}

// Wisdom's noise: smooth value noise in -1..1.
fn hash(p: vec2<f32>) -> f32 {
    var p3 = fract(vec3<f32>(p.x, p.y, p.x) * 0.2031);
    p3 += dot(p3, p3.yzx + 19.19);
    return fract((p3.x + p3.y) * p3.z);
}

fn noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (vec2<f32>(-2.0) * f + 3.0);
    return 2.0 * mix(
        mix(hash(i), hash(i + vec2<f32>(1.0, 0.0)), u.x),
        mix(hash(i + vec2<f32>(0.0, 1.0)), hash(i + vec2<f32>(1.0, 1.0)), u.x),
        u.y) - 1.0;
}

// animationOffset: a velocity integrated around an hour-long circle, so motion stays
// continuous when the time wraps (Horizon's frame.time wraps every hour too).
fn animation_offset(velocity: vec2<f32>) -> vec2<f32> {
    let period = 3600.0;
    let phase = frame.time * (TAU / period);
    let radius = period / TAU;
    let s = sin(phase);
    let c = cos(phase);
    return radius * vec2<f32>(velocity.x * s + velocity.y * (c - 1.0), velocity.x * (1.0 - c) + velocity.y * s);
}

fn mist_color(c: Commons) -> vec3<f32> {
    return (vec3<f32>(0.6) + SKY_RGB * 0.5) * (luma(c.sun) * 0.1);
}

// calc_atmosphere: the sky's colour toward `v` (unit), at the point `sphere` (HDR, linear).
fn calc_atmosphere(sphere: vec3<f32>, v: vec3<f32>, c: Commons) -> vec3<f32> {
    let h = pow(max(normalize(sphere).y, 0.0), 2.0);
    var at = SKY_RGB;
    at = mix(at, vec3<f32>(0.7), max(0.0, c.cloud_coverage));
    at *= 1.0 - (0.5 - frame.rain * 0.3) * h;

    let h2 = pow(max(0.0, 1.0 - h * 1.4), 2.0);
    at += h2 * mist_color(c) * clamp(length(sphere) / 512.0, 0.0, 1.0) * 3.5;

    let vds = max(dot(v, frame.light_direction), 0.0) * (1.0 - c.ext_shadow);
    let k = max(frame.light_direction.y * 2.0 + 1.0, 0.01);
    at = mix(at, c.sun + c.ambient, smoothstep(0.1, 1.0, h2 * pow(vds, k)));
    // Wisdom's multiplier is 0 at night, which turns the sky and the fog black once rain
    // hides the stars: keep a dim moonlit floor (Horizon port change).
    at *= max(0.008 * night_brightness, luma(c.ambient) * 1.2 - 0.02);

    at += c.sun * 0.009 * vds * (0.7 + c.cloud_coverage);
    at += c.sun * 0.015 * pow(vds, 8.0) * (0.7 + c.cloud_coverage);
    at += c.sun * 0.22 * pow(vds, 30.0) * (0.7 + c.cloud_coverage);
    at += SKY_RGB * 0.003;
    return at;
}

// calc_clouds: Wisdom's flat cloud layer (rgb its colour, a its cover).
fn calc_clouds(sphere: vec3<f32>, cam: vec3<f32>, dot_s: f32, c: Commons) -> vec4<f32> {
    if sphere.y < 0.0 {
        return vec4<f32>(0.0);
    }
    var p = sphere / max(sphere.y, 0.001) * 768.0;
    p += noise((p.xz + cam.xz) * 0.001 + animation_offset(vec2<f32>(0.0025))) * 200.0 / sphere.y;
    var uv = p.xz + cam.xz;
    uv += animation_offset(vec2<f32>(2.5, 0.0));
    uv *= 0.002;
    uv.y *= 0.75;
    var n = noise(uv * vec2<f32>(0.5, 1.0)) * 0.5;
    uv += vec2<f32>(n * 0.5, 0.3) * OCTAVE_C;
    uv *= 3.0;
    n += noise(uv) * 0.25;
    uv += vec2<f32>(n * 0.9, 0.2) * OCTAVE_C + animation_offset(vec2<f32>(0.025, 0.0)) + vec2<f32>(0.0, 0.2);
    uv *= 3.01;
    n += noise(uv) * 0.105;
    uv += vec2<f32>(n * 0.4, 0.1) * OCTAVE_C + animation_offset(vec2<f32>(0.0075, 0.0)) + vec2<f32>(0.0, 0.1);
    uv *= 3.02;
    n += noise(uv) * 0.0625;
    n = smoothstep(0.0, 1.0, n + c.cloud_coverage);
    n *= smoothstep(0.0, 140.0, sphere.y);
    let col = mist_color(c) + pow(dot_s, 3.0) * (1.0 - n) * c.sun * 0.3 * (1.0 - c.ext_shadow);
    return vec4<f32>(col, 0.5 * n);
}

// get_exposure (without the scene-average term): brighter in the dark, dimmer in the sun.
fn get_exposure(c: Commons) -> f32 {
    let eye = pow(frame.eye_light_smooth.y, 6.0) * luma(c.sun);
    return EXPOSURE * (1.8 - clamp(eye, 0.0, 1.2)) * exposure_mul;
}

fn agx_lut_sample(coord: vec3<f32>) -> vec3<f32> {
    let size = 33.0;
    let dims = vec2<f32>(1089.0, 33.0);
    let pos = clamp(coord, vec3<f32>(0.0), vec3<f32>(1.0)) * (size - 1.0);
    let b0 = floor(pos.b);
    let b1 = min(b0 + 1.0, size - 1.0);
    let uv0 = (vec2<f32>(b0 * size + pos.r, pos.g) + 0.5) / dims;
    let uv1 = (vec2<f32>(b1 * size + pos.r, pos.g) + 0.5) / dims;
    let a = textureSampleLevel(agx_lut, agx_lut_sampler, uv0, 0.0).rgb;
    let b = textureSampleLevel(agx_lut, agx_lut_sampler, uv1, 0.0).rgb;
    return mix(a, b, fract(pos.b));
}

// tonemap: HDR linear in, display out. AgX (Wisdom's default) or the ACES fit.
fn tonemap(hdr: vec3<f32>) -> vec3<f32> {
    if agx_tonemap {
        let to_2020 = mat3x3<f32>(
            vec3<f32>(0.6274, 0.0691, 0.0164),
            vec3<f32>(0.3293, 0.9195, 0.0880),
            vec3<f32>(0.0433, 0.0113, 0.8956));
        let inset = mat3x3<f32>(
            vec3<f32>(0.856627153315983, 0.137318972929847, 0.111898212999950),
            vec3<f32>(0.095121240538159, 0.761241990602591, 0.076799418603190),
            vec3<f32>(0.048251606145858, 0.101439036467562, 0.811302368396859));
        let min_ev = -12.4739311883324;
        let max_ev = 4.02606881166759;
        var c = to_2020 * hdr;
        c = inset * max(c, vec3<f32>(0.0));
        c = clamp((log2(max(c, vec3<f32>(1e-10))) - min_ev) / (max_ev - min_ev), vec3<f32>(0.0), vec3<f32>(1.0));
        return agx_lut_sample(c);
    }
    let a = 2.51;
    let b = 0.03;
    let cc = 2.43;
    let d = 0.59;
    let e = 0.14;
    let c = clamp((hdr * (a * hdr + b)) / (hdr * (cc * hdr + d) + e), vec3<f32>(0.0), vec3<f32>(1.0));
    return pow(c, vec3<f32>(0.7 / 2.2));
}

// A per-pixel jitter (stands in for Wisdom's bayer_4x4).
fn pixel_noise(pixel: vec2<f32>) -> f32 {
    return fract(52.9829189 * fract(dot(pixel, vec2<f32>(0.06711056, 0.00583715))));
}

// The sky along `dir`, as calc_sky_with_sun draws it (without the sun disk), HDR.
fn sky_color(dir: vec3<f32>, c: Commons, with_clouds: bool) -> vec3<f32> {
    let sphere = dir * 512.0 + vec3<f32>(0.0, frame.camera_position.y, 0.0);
    var sky = calc_atmosphere(sphere, dir, c);
    if with_clouds {
        let clouds = calc_clouds(dir * 512.0, frame.camera_position, max(dot(dir, frame.light_direction), 0.0), c);
        sky = mix(sky, clouds.rgb, clouds.a);
    }
    return sky;
}
