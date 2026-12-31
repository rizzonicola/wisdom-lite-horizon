// Wisdom Shaders V3 by bobcao3 (Apache License 2.0), ported to Horizon. Modified:
// mobs, block entities (chests, signs...), dropped and framed items and the
// first-person hand, lit by Wisdom's light in Horizon's entity stage (API 0.2).
// The API 0.1 pack could not light these at all and relit them in a post pass by
// one frame-wide ratio, telling water from mobs by a mark in its colour's low
// bits; the entity stage does it per surface, with the same lighting as terrain
// (lighting.wgsl), so that machinery is gone.

fn axis_aligned(n: vec3<f32>) -> bool {
    let a = abs(n);
    return max(a.x, max(a.y, a.z)) > 0.99;
}

fn entity(input: EntityInput) -> Surface {
    let c = commons();
    let exposure = get_exposure(c);
    let o = omega();
    let alpha = input.albedo.a * input.tint.a;

    // Particles keep vanilla's light: many are glows of their own, and Wisdom's
    // light would only dim them. So does everything while relighting is off,
    // and a surface Horizon ranks as a light source of its own (spider and
    // enderman eyes, a warden's glow, a blaze): `light_source_tier`, not
    // `full_light`, which is also true of any mob merely standing in full
    // block and sky light and would exempt it from shadows and fog. Omega's
    // boost reaches all of these through the vanilla lightmap, and the
    // coloured lights Horizon adds to its own draw are added here too.
    if !relight_entities || input.kind == 4u || input.light_source_tier > 0u {
        // Display values, as vanilla lays the hurt flash over the surface:
        // one encode for albedo times tint, the overlay encoded only where
        // a flash actually is, and shade folded into the light's encode.
        var base_display = to_display(input.albedo.rgb * input.tint.rgb);
        if input.overlay.a > 0.0 {
            base_display = mix(base_display, to_display(input.overlay.rgb), input.overlay.a);
        }
        var light = input.lightmap;
        if held_lights {
            // Capped at full light, but never below the lightmap itself, so
            // an Omega-boosted lightmap above 1 is not pulled back down.
            light = max(light, min(light + input.colored_light, vec3<f32>(1.0)));
        }
        let display = base_display * to_display(light * max(input.shade, 0.0));
        return vanilla_finish(display, input.position, c, exposure, o, alpha);
    }

    // The surface's own colour in linear light: texture times tint. Wisdom's
    // light shades the surface itself by its normal, and `input.tint` carries
    // no directional shade -- except a block drawn as an entity (a falling
    // block, primed TNT, a block display, a block a piston moves:
    // `entity_material` 1 in the manifest), whose tint keeps its faces' shade
    // and whose `shade` is 1. That shade is divided back out, as the terrain
    // stage does, or Wisdom would shade those faces twice. A dropped, framed
    // or held block item (material 2, every item) is told the same way when
    // its tint is the neutral grey of a face shade on an axis-aligned face.
    var albedo = input.albedo.rgb * input.tint.rgb;
    if input.entity_material != 0u && input.shade >= 0.999 && axis_aligned(input.normal) {
        let shade = face_shade(input.normal);
        if shade < 1.0 {
            let tint_display = to_display(input.tint.rgb);
            let hi = max(tint_display.r, max(tint_display.g, tint_display.b));
            let lo = min(tint_display.r, min(tint_display.g, tint_display.b));
            let neutral_face_shade = hi - lo < 0.04 && abs(hi - shade) < 0.03;
            if input.entity_material == 1u || neutral_face_shade {
                albedo = input.albedo.rgb
                    * min(input.tint.rgb / face_shade_linear(input.normal), vec3<f32>(1.0));
            }
        }
    }
    // Vanilla's hurt flash, laid over the surface in display space as
    // vanilla does; encoded and decoded only where a flash actually is.
    if input.overlay.a > 0.0 {
        albedo = to_linear(mix(to_display(albedo), to_display(input.overlay.rgb), input.overlay.a));
    }

    var color = wisdom_light(albedo, input.normal, input.position, input.screen,
        input.light, input.colored_light, false, 0.9999, 0.0001, c);
    // Night vision: lift toward vanilla's lightmap, as the terrain does.
    color = night_vision_lift(color, albedo, input.lightmap, o);
    // Omega's gamma boost, the same lift the terrain gets, so a mob does not
    // stay dark on uniformly lit ground (or glow on dark ground).
    color = omega_lift(color, albedo, exposure, o);
    return finish(color, input.position, c, exposure, o, alpha);
}
