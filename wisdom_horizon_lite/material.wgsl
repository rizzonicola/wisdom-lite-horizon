// Wisdom Shaders V3 by bobcao3 (Apache License 2.0), ported to Horizon. Modified: the
// terrain material stage and its water. The lighting itself is in lighting.wgsl,
// shared with the entity stage. API 0.2 inputs are linear light, so the colours
// Wisdom expects in display values are encoded on entry and the result is decoded
// back in `finish` (lighting.wgsl).
override water_reflections: bool = false;

// --- Water --------------------------------------------------------------------

fn position_at(screen: vec2<f32>, depth: f32) -> vec3<f32> {
    let clip = vec4<f32>(screen.x * 2.0 - 1.0, 1.0 - screen.y * 2.0, depth, 1.0);
    let view = frame.projection_inverse * clip;
    return (frame.view_inverse * vec4<f32>(view.xyz / view.w, 0.0)).xyz;
}

fn water_normal(world: vec2<f32>) -> vec3<f32> {
    let e = 0.08;
    var h = vec3<f32>(0.0);
    for (var i = 0; i < 3; i++) {
        let s = f32(i);
        let scale = 0.9 * pow(1.9, s);
        let amp = 0.5 * pow(0.5, s);
        let q = world * scale + animation_offset(vec2<f32>(0.6, 0.35) * (1.0 + s * 0.45));
        h.x += noise(q) * amp;
        h.y += noise(q + vec2<f32>(e * scale, 0.0)) * amp;
        h.z += noise(q + vec2<f32>(0.0, e * scale)) * amp;
    }
    let strength = 0.09 + frame.rain * 0.1;
    return normalize(vec3<f32>((h.x - h.y) / e * strength, 1.0, (h.x - h.z) / e * strength));
}

fn shade_water(input: MaterialInput, c: Commons, exposure: f32, o: Omega) -> Surface {
    let world = input.position + frame.camera_position;
    var n = input.normal;
    // The water's top face (its normal points up): the waves are in the normal,
    // as in Wisdom, so the surface itself stays flat.
    if input.normal.y > 0.99 {
        n = water_normal(world.xz);
        if dot(n, input.normal) < 0.0 {
            n = -n;
        }
    }
    let nvpos = normalize(input.position);
    let ndv = clamp(dot(n, -nvpos), 0.0, 1.0);
    let fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
    let sky_seen = smoothstep(0.3, 0.9, input.light.y);

    // What lies behind, already shaded and tonemapped by this pack. `opaque_color`
    // is linear light in API 0.2: the display colour behind, decoded, which is
    // the space this mixing was written in.
    let size = vec2<f32>(textureDimensions(opaque_depth));
    let bent = clamp(input.screen + n.xz * 0.02, vec2<f32>(0.0), vec2<f32>(1.0));
    let texel = vec2<i32>(clamp(bent * size, vec2<f32>(0.0), size - 1.0));
    let behind_depth = textureLoad(opaque_depth, texel, 0);
    let behind = textureLoad(opaque_color, texel, 0).rgb;
    var thickness = 24.0;
    if behind_depth > 0.0 {
        thickness = clamp(distance(position_at(bent, behind_depth), input.position), 0.0, 24.0);
    }
    let absorb = exp(-thickness * vec3<f32>(0.42, 0.11, 0.07));
    // The water's own colour in linear light: the display-space product
    // Wisdom wrote, decoded, is exactly this product, so no pow either way.
    let albedo = input.albedo.rgb * input.shaded_tint.rgb;
    // The water's own body colour under Omega's boost, lifted here in HDR as
    // the terrain is. What lies behind already carries the pack's lift and
    // the mirror already carries vanilla's boosted lightmap, so the finished
    // colour below is not multiplied again.
    let body_hdr = omega_lift(albedo
        * (c.ambient * mclightmap_simulated_gi(input.light.y) + TORCH_COLOR * mclightmap_attenuation(input.light.x)) * 0.6,
        albedo, exposure, o);
    let body = to_linear(tonemap(body_hdr * exposure));
    let refracted = behind * absorb + body * (1.0 - absorb);

    // Underground (`sky_seen` 0) the reflection contributes exactly nothing,
    // so the sky, its clouds and the mirror are not evaluated at all.
    var reflected = vec3<f32>(0.0);
    if sky_seen > 0.0 {
        let r = reflect(nvpos, n);
        reflected = to_linear(tonemap(sky_color(r, c, true) * exposure)) * sky_seen;
        if water_reflections && frame.has_reflection == 1u {
            let m = textureSampleLevel(reflection, reflection_sampler, clamp(input.screen + n.xz * 0.03, vec2<f32>(0.0), vec2<f32>(1.0)), 0.0);
            // Horizon draws the mirror with vanilla's lighting: bring it to this pack's light, by how
            // the two compare for a grey surface lit as the water is (Horizon port change).
            // The mirror is linear light in API 0.2 and the ratio a display-space
            // one, so scaling the mirror is one scalar pow, not two vec3 pows.
            let ratio = mirror_light_ratio(input, c, exposure, o);
            reflected = mix(reflected, m.rgb * pow(ratio, 2.2), sky_seen * 0.85);
        }
    }

    // The shadow fetch serves only the glint: skip it when the transition
    // shadow or the geometry already makes the glint exactly zero.
    let h = normalize(frame.light_direction - nvpos);
    let ndh = max(dot(n, h), 0.0);
    var shadow_a = 1.0;
    if c.ext_shadow < 1.0 && ndh > 0.0 {
        shadow_a = fetch_shadow(input.position, input.normal, input.screen, c).a;
    }
    // Rain clouds hide the sun: the glint fades with them (Horizon port change).
    let glint = pow(ndh, 300.0) * 6.0 * (1.0 - shadow_a) * (1.0 - c.ext_shadow)
        * (1.0 - 0.9 * bad_weather());
    let spec = to_linear(tonemap(c.sun * glint * exposure));

    var col = mix(refracted, reflected, fresnel) + spec;
    col = mix(col, refracted, frame.in_water);
    // Toward Omega's maximum the water takes its own colour at the same
    // uniform brightness as the terrain (its albedo through the tonemap, as
    // a glowing block shows), so at 1500% a lake is as uniform as its shore
    // and no reflection or glint contrasts with it.
    if o.uniform_blend > 0.0 {
        let own = to_linear(tonemap(albedo * (1.6 / max(exposure, 0.01))));
        col = mix(col, own, o.uniform_blend);
    }
    // The same fog as the terrain (finish), so water greys out in the rain like the land does.
    let out = display_fog(to_display(min(col, vec3<f32>(1.0))), input.position, c, exposure, o);
    return Surface(vec4<f32>(to_linear(out), 1.0));
}

// How much brighter or darker this pack lights a grey surface than vanilla does, where `input` is
// (display-space luminance ratio), for pictures Horizon draws with vanilla's light.
fn mirror_light_ratio(input: MaterialInput, c: Commons, exposure: f32, o: Omega) -> f32 {
    let grey = 0.18;
    var light = c.ambient * mclightmap_simulated_gi(input.light.y) + TORCH_COLOR * mclightmap_attenuation(input.light.x);
    if in_overworld() {
        light += c.sun * (1.0 - c.ext_shadow) * 0.25 * pow(input.light.y, 4.0);
    }
    // Both sides under the same Omega boost: the mirror's vanilla lightmap
    // already carries it, so this pack's grey is lifted too, instead of the
    // ratio darkening the mirror for a boost the water then applied again.
    let ours = luma(tonemap(omega_lift(vec3<f32>(grey) * light, vec3<f32>(grey), exposure, o) * exposure));
    let vanilla = luma(vec3<f32>(pow(grey, 1.0 / 2.2)) * to_display(input.lightmap));
    return clamp(ours / max(vanilla, 0.004), 0.05, 1.5);
}

// --- The material -------------------------------------------------------------

fn material(input: MaterialInput) -> Surface {
    let c = commons();
    let exposure = get_exposure(c);
    let o = omega();
    if input.fluid == 1u {
        return shade_water(input, c, exposure, o);
    }
    let foliage = input.material == MAT_LEAVES || input.material == MAT_PLANT
        || input.material == MAT_TALL_LOWER || input.material == MAT_TALL_UPPER
        || input.material == MAT_VINE;
    // `shaded_tint` is the old API 0.1 `tint`: the biome colour with vanilla's
    // face shade and ambient occlusion in it, in linear light. Reading `tint`,
    // `shade` or `ao` apart would make terrain take a third again its memory,
    // so the face shade is divided back out as before -- in linear light,
    // where the display-space division and cap are exactly this, with no pow.
    var tint = min(input.shaded_tint.rgb, vec3<f32>(1.0));
    if !foliage {
        tint = min(input.shaded_tint.rgb / face_shade_linear(input.normal), vec3<f32>(1.0));
    }
    let albedo = input.albedo.rgb * tint;

    // LabPBR maps when the resource packs have them; Wisdom's defaults otherwise.
    // `emission` is the block's light level over 15 in API 0.2 (a torch 14/15, a
    // lantern 1, one candle 3/15), so the curve below starts above a candle.
    var roughness = 0.9999;
    var metalic = 0.0001;
    var emissive = smoothstep(0.3, 0.9, input.emission);
    if block_pbr_maps() {
        let spec = block_specular_map(input.uv);
        roughness = clamp(1.0 - spec.r, 0.0001, 0.9999);
        metalic = clamp(spec.g, 0.0001, 0.9999);
        if spec.a < 0.995 {
            emissive = max(emissive, spec.a);
        }
    }

    var color = wisdom_light(albedo, input.normal, input.position, input.screen,
        input.light, input.colored_light, foliage, roughness, metalic, c);

    // Glowing blocks (fire, lava, glowstone, torches): Wisdom's emissive mix, but scaled against
    // the exposure so they show their own colour instead of burning out to white when the
    // night raises the exposure (Horizon port change).
    color = mix(color, albedo * (1.6 * emissive_brightness / exposure), emissive);
    // Night vision: lift toward vanilla's lightmap.
    color = night_vision_lift(color, albedo, input.lightmap, o);
    // Omega's gamma boost, which this pack's own lighting would otherwise ignore.
    color = omega_lift(color, albedo, exposure, o);

    return finish(color, input.position, c, exposure, o, input.albedo.a);
}
