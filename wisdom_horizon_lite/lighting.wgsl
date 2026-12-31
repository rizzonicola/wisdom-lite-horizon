// Wisdom Shaders V3 by bobcao3 (Apache License 2.0), ported to Horizon. Modified: the
// deferred lighting of composite2 and the fog of composite3, done per surface in
// Horizon's material and entity stages (forward shading), with Horizon's shadow map
// and samplers. Shared by both stages so terrain, mobs, items and chests are lit by
// the same light.
override shadows: bool = true;
override shadow_filter: bool = false;
override cloud_shadow: bool = false;
override held_lights: bool = true;
// Horizon port option: how bright glowing blocks are (1 shows their texture's own colour).
override emissive_brightness: f32 = 1.0;
// Light mobs, items and chests with Wisdom's light (the entity stage); off, they
// keep vanilla's light.
override relight_entities: bool = true;
// Horizon port option: how much rain thickens the fog, from Wisdom's own (1) to none (0).
override rain_fog: f32 = 0.5;

const TORCH_COLOR: vec3<f32> = vec3<f32>(0.2435, 0.0921, 0.01053) * 3.0;

// --- Lighting.glsl.frag -------------------------------------------------------

fn positive(a: f32) -> f32 {
    return max(0.0000001, a);
}

fn mclightmap_attenuation(lm: f32) -> f32 {
    let falloff = 5.0;
    return max(0.0, exp(-(1.0 - lm) * falloff) - exp(-falloff));
}

fn mclightmap_simulated_gi(ld: f32) -> f32 {
    return 0.4 * (-1.333 / (3.0 * pow(ld, 3.0) + 1.0) + 1.333) * 2.0;
}

fn oren_diffuse(v: vec3<f32>, l: vec3<f32>, n: vec3<f32>, r: f32, ndl: f32, ndv: f32) -> f32 {
    let t = max(ndl, ndv);
    let g = max(0.0, dot(v - n * ndv, l - n * ndl));
    let c = g / t - g * t;
    let a = 0.285 / (r + 0.57) + 0.5;
    let b = 0.45 * r / (r + 0.09);
    return positive(ndl) * (b * c + a);
}

fn fresnel_schlick_roughness(cos_theta: f32, f0: vec3<f32>, roughness: f32) -> vec3<f32> {
    return f0 + (max(vec3<f32>(1.0 - roughness), f0) - f0) * pow(1.0 - cos_theta, 5.0);
}

fn geometry_schlick_ggx(ndv: f32, k: f32) -> f32 {
    return ndv / (ndv * (1.0 - k) + k);
}

fn distribution_ggx(n: vec3<f32>, h: vec3<f32>, roughness: f32) -> f32 {
    let a = roughness * roughness;
    let a2 = a * a;
    let ndh = positive(dot(n, h));
    var denom = ndh * ndh * (a2 - 1.0) + 1.0;
    denom = PI * denom * denom;
    return a2 / denom;
}

// light_calc_PBR: Oren-Nayar diffuse, GGX specular and light through thin surfaces.
fn light_calc_pbr(color: vec3<f32>, attenuation: f32, l: vec3<f32>, n: vec3<f32>, nvpos: vec3<f32>,
    albedo: vec3<f32>, roughness: f32, metalic: f32, thickness: f32) -> vec3<f32> {
    let ndv = positive(dot(n, -nvpos));
    let ndl = positive(dot(n, l));
    let oren = oren_diffuse(-nvpos, l, n, roughness, ndl, ndv);
    var att = max(0.0, attenuation * oren);
    att += 0.9 * attenuation * (1.0 - att) * max(0.0, pow(1.0 - thickness, 3.0) * (0.5 + 0.5 * dot(l, nvpos)));
    let radiance = att * color;

    let f0 = mix(vec3<f32>(0.01), albedo, metalic);
    let h = normalize(l - nvpos);
    let ndf = distribution_ggx(n, h, roughness);
    let g = geometry_schlick_ggx(ndv, roughness) * geometry_schlick_ggx(ndl, roughness);
    let f = fresnel_schlick_roughness(positive(dot(h, -nvpos)), f0, roughness);
    let kd = max(vec3<f32>(0.0), vec3<f32>(1.0) - f) * (1.0 - metalic);
    let specular = ndf * g * f / (4.0 * ndv * ndl + 0.001);
    return (kd / PI * albedo + specular) * radiance;
}

// light_fetch_shadow: rgb the light let through (tinted under water and stained glass),
// a how much is in shadow (0 lit, 1 dark). Wisdom's jittered 3x3 kernel, with Horizon's
// comparison sampler in place of the depth reads.
fn fetch_shadow(position: vec3<f32>, normal: vec3<f32>, screen: vec2<f32>, c: Commons) -> vec4<f32> {
    if !shadows || frame.has_shadow == 0u {
        return vec4<f32>(1.0, 1.0, 1.0, 0.0);
    }
    let texel = max(frame.shadow_center_texel, 0.01);
    let p = shadow_position(position + normal * texel * 0.6);
    if any(p.xy <= vec2<f32>(0.0)) || any(p.xy >= vec2<f32>(1.0)) || p.z >= 1.0 {
        return vec4<f32>(1.0, 1.0, 1.0, 0.0);
    }
    var lit = 0.0;
    var clear = 0.0;
    if shadow_filter {
        let n = pixel_noise(screen * frame.resolution);
        for (var i = -1; i < 2; i++) {
            for (var j = -1; j < 2; j++) {
                let jitter = fract(n + f32(i * j) * 0.17) * (1.0 + c.cloud_coverage * 2.0) * 0.7 + 0.3;
                let o = vec2<f32>(f32(i), f32(j)) * jitter * 0.001;
                lit += textureSampleCompareLevel(shadow_map, shadow_sampler, p.xy + o, p.z);
                clear += textureSampleCompareLevel(shadow_map_translucent, shadow_sampler, p.xy + o, p.z);
            }
        }
        lit /= 9.0;
        clear /= 9.0;
    } else {
        lit = textureSampleCompareLevel(shadow_map, shadow_sampler, p.xy, p.z);
        clear = textureSampleCompareLevel(shadow_map_translucent, shadow_sampler, p.xy, p.z);
    }
    // Light that reached the surface through water or glass takes its colour.
    // `shadow_color` is linear light in API 0.2, as the tint Wisdom wants.
    let through = max(lit - clear, 0.0);
    var tint = vec3<f32>(1.0);
    if through > 0.0 {
        let size = vec2<f32>(textureDimensions(shadow_color));
        let s = textureLoad(shadow_color, vec2<i32>(clamp(p.xy * size, vec2<f32>(0.0), size - 1.0)), 0);
        tint = select(s.rgb, s.rgb * vec3<f32>(0.6, 0.85, 0.9), s.a >= 1.0);
    }
    let light = (vec3<f32>(clear) + through * tint) / max(lit, 1e-4);
    return vec4<f32>(light, 1.0 - lit);
}

// Wisdom's light on one surface, HDR: the sun or moon through the shadow map, the
// ambient sky light, torch light and held light sources. `albedo` and `colored`
// are linear (the coloured lights are encoded to the display values Wisdom's
// curves expect only where one actually reaches), `light` the block and sky
// levels (0..1). Terrain and entities share this, so a mob in a tree's shade
// is as dark as the ground under it.
fn wisdom_light(albedo: vec3<f32>, normal: vec3<f32>, position: vec3<f32>, screen: vec2<f32>,
    light: vec2<f32>, colored: vec3<f32>, foliage: bool, roughness: f32, metalic: f32,
    c: Commons) -> vec3<f32> {
    let nvpos = normalize(position);
    var color = vec3<f32>(0.0);
    if in_overworld() {
        // At the transition shadow's peak the sun term is exactly zero, so
        // the shadow fetch and PBR would be computed only to be multiplied
        // away; the ambient term below still applies.
        if c.ext_shadow < 1.0 {
            let shadow = fetch_shadow(position, normal, screen, c);
            var shade = shadow.a;
            if frame.eye_in == 1u {
                shade = max(shade, 1.0 - light.y);
            }
            var attenuation = 1.0 - max(c.ext_shadow, shade);
            if cloud_shadow {
                let clouds = calc_clouds(frame.light_direction * 512.0, frame.camera_position + position, 0.0, c);
                attenuation *= max(0.0, 1.0 - clouds.a * 1.6);
            }
            // Thin plants let light through (Wisdom's subsurface term, by shadow thickness).
            let thickness = select(1.0, shade, foliage);
            color += light_calc_pbr(c.sun * shadow.rgb, attenuation, frame.light_direction, normal, nvpos,
                albedo, roughness, metalic, thickness);
        }
        color += mclightmap_simulated_gi(light.y) * albedo * c.ambient;
    } else {
        color += albedo * c.ambient;
    }
    color += mclightmap_attenuation(light.x) * albedo * TORCH_COLOR;
    // Held and dropped light sources (Horizon's dynamic lights, coloured by the
    // manifest's [[lights]]), on the same curve as Wisdom's torch light.
    if held_lights && any(colored > vec3<f32>(0.0)) {
        let colored_display = to_display(colored);
        let reach = max(colored_display.r, max(colored_display.g, colored_display.b));
        let tint = colored_display / max(reach, 1e-4);
        color += mclightmap_attenuation(reach) * albedo * tint * luma(TORCH_COLOR) * 3.0;
    }
    return color;
}

// --- composite3: calc_fog_height ----------------------------------------------

// Where Wisdom's fog is full: 512 blocks scaled by the cloud cover, of which rain's share is
// scaled by rain_fog (clear skies keep Wisdom's 0.25 cover).
fn fog_end(c: Commons) -> f32 {
    let cover = 0.25 + (c.cloud_coverage - 0.25) * rain_fog;
    return 512.0 * (1.0 - cover);
}

fn fog_height(position: vec3<f32>, start: f32, end: f32, color: vec3<f32>, fog: vec3<f32>) -> vec3<f32> {
    var k = 1.0 - clamp((end - length(position)) / (end - start), 0.0, 1.0);
    k *= clamp((end - position.y) / (end - start), 0.0, 1.0);
    k = pow(k, (1.0 - frame.rain * rain_fog) * 0.5 + 0.5);
    return mix(color, fog, k);
}

// A boss whose fog vanilla thickens over the world (the ender dragon, the
// Wither); a raid's bar brings no such fog.
fn boss_fog() -> bool {
    return frame.boss_battle == 1u || frame.boss_battle == 2u;
}

// Whether Wisdom's height fog and render-distance edge fade apply here: the
// Overworld in air, with no effect or boss fog of vanilla's to take over, and
// Omega's NoFog off. Blindness, darkness and a boss replace Wisdom's fog with
// vanilla's instead of stacking the two.
fn wisdom_fog_applies(o: Omega) -> bool {
    return in_overworld() && frame.eye_in == 0u && !o.nofog
        && frame.blindness <= 0.0 && frame.darkness_factor <= 0.0 && !boss_fog();
}

// Whether vanilla's fog is mixed in here: under water, in lava or powder snow,
// blind, in darkness, under a boss's fog and outside the Overworld. Omega's
// NoFog clears the atmospheric kind (air, any dimension, effects and boss
// included) and, with its fluids option, the fluid kinds too, so the pack
// gates on the published flags instead of trusting `vanilla_fog` to already
// reflect Omega's render_fog distances.
fn vanilla_fog_applies(o: Omega) -> bool {
    if o.nofog {
        return frame.eye_in != 0u && !o.fluids;
    }
    return !in_overworld() || frame.eye_in != 0u || frame.blindness > 0.0
        || frame.darkness_factor > 0.0 || boss_fog();
}

// Wisdom's fog, then the sky itself at the edge of the render distance (hides
// the border), and vanilla's fog where `vanilla_fog_applies` says. The result
// is decoded to linear light for API 0.2.
fn finish(hdr: vec3<f32>, position: vec3<f32>, c: Commons, exposure: f32, o: Omega, alpha: f32) -> Surface {
    var color = hdr;
    let dir = normalize(position);
    if wisdom_fog_applies(o) {
        color = fog_height(position, 0.0, fog_end(c), color, calc_atmosphere(position, dir, c));
        let edge = smoothstep(frame.render_distance * 0.8, frame.render_distance * 0.98, length(position.xz));
        if edge > 0.0 {
            color = mix(color, sky_color(dir, c, false), edge);
        }
    }
    var out = tonemap(max(color, vec3<f32>(0.0)) * exposure);
    if vanilla_fog_applies(o) {
        out = mix(out, to_display(frame.fog_color), vanilla_fog(position));
    }
    return Surface(vec4<f32>(to_linear(out), alpha));
}

// finish's fog for a colour already in display space (water, and surfaces
// Horizon lights with vanilla's light): Wisdom's height fog and the sky at
// the render-distance edge, tonemapped, then vanilla's fog where finish
// uses it. Without this, a mob on vanilla's light or a particle would stay
// sharp against fogged terrain in the Overworld, because `[frame] fog =
// "pack"` stops Horizon fogging what the entity stage returns.
fn display_fog(display: vec3<f32>, position: vec3<f32>, c: Commons, exposure: f32, o: Omega) -> vec3<f32> {
    var out = display;
    let dir = normalize(position);
    if wisdom_fog_applies(o) {
        let end = fog_end(c);
        var k = 1.0 - clamp((end - length(position)) / end, 0.0, 1.0);
        k *= clamp((end - position.y) / end, 0.0, 1.0);
        k = pow(k, (1.0 - frame.rain * rain_fog) * 0.5 + 0.5);
        // Each tonemap is an AgX LUT read; skip the ones whose blend is
        // exactly zero, which is most nearby water and vanilla-lit pixels.
        if k > 0.0 {
            out = mix(out, tonemap(max(calc_atmosphere(position, dir, c), vec3<f32>(0.0)) * exposure), k);
        }
        let edge = smoothstep(frame.render_distance * 0.8, frame.render_distance * 0.98, length(position.xz));
        if edge > 0.0 {
            out = mix(out, tonemap(max(sky_color(dir, c, false), vec3<f32>(0.0)) * exposure), edge);
        }
    }
    if vanilla_fog_applies(o) {
        out = mix(out, to_display(frame.fog_color), vanilla_fog(position));
    }
    return out;
}

// A surface Horizon lights with vanilla's light (an entity while relighting
// is off, a glowing eye, a particle): `display` is its colour in display
// values, fogged exactly as the terrain is and decoded to linear light.
// Omega's gamma boost already reaches these through the vanilla lightmap, so
// no lift is added here.
fn vanilla_finish(display: vec3<f32>, position: vec3<f32>, c: Commons, exposure: f32, o: Omega, alpha: f32) -> Surface {
    let out = display_fog(display, position, c, exposure, o);
    return Surface(vec4<f32>(to_linear(out), alpha));
}

// Night vision: lift toward vanilla's lightmap. The lightmap already carries
// Omega's gamma boost, so the target is divided by the boost the lift is
// about to apply; otherwise night vision and Omega would count it twice.
fn night_vision_lift(color: vec3<f32>, albedo: vec3<f32>, lightmap: vec3<f32>, o: Omega) -> vec3<f32> {
    if frame.night_vision <= 0.0 {
        return color;
    }
    let nv_target = albedo * lightmap * 1.5 / o.mul;
    return mix(color, nv_target, frame.night_vision);
}

// Vanilla darkens block faces by direction; Wisdom runs with that off (oldLighting=false)
// and lights faces itself, so the shade is taken back out of the tint.
// `face_shade` decoded to linear light (the display values above to the 2.2
// power), for dividing the shade out of a linear tint without a pow.
fn face_shade_linear(n: vec3<f32>) -> f32 {
    let a = abs(n);
    if a.y > 0.99 {
        return select(0.21763764, 1.0, n.y > 0.0);
    }
    if a.z > 0.99 {
        return 0.61206560;
    }
    if a.x > 0.99 {
        return 0.32503696;
    }
    return 1.0;
}

fn face_shade(n: vec3<f32>) -> f32 {
    let a = abs(n);
    if a.y > 0.99 {
        return select(0.5, 1.0, n.y > 0.0);
    }
    if a.z > 0.99 {
        return 0.8;
    }
    if a.x > 0.99 {
        return 0.6;
    }
    return 1.0;
}
