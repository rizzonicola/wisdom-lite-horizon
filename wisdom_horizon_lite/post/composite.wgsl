// Wisdom Shaders V3 by bobcao3 (Apache License 2.0), ported to Horizon. Modified: bloom
// and vignette as a Horizon post pass (Wisdom's TAA is not possible there).
// Bloom, an underwater tint, and the colour grade: contrast, saturation and a vignette.
// `scene_color` is linear light in API 0.2; the grade was written in display
// values, so the scene is encoded on entry and the result decoded on exit.
override bloom_strength: f32 = 0.3;
override contrast: f32 = 1.0;
override saturation: f32 = 1.0;
override vignette: bool = true;

fn post(input: PostInput) -> vec4<f32> {
    let scene = skyline(input.uv,
        to_display(textureSampleLevel(scene_color, linear_sampler, input.uv, 0.0).rgb));
    // Bloom (off in Lite) and the underwater tint work in linear light;
    // above water with no bloom the display colour is already the grade's
    // input, so the decode/encode pair is skipped for the whole frame.
    var d = scene;
    let bloom = bloom_at(input.uv) * bloom_strength;
    if frame.in_water > 0.0 || any(bloom != vec3<f32>(0.0)) {
        var c = to_linear(scene) + bloom;
        // Under water: blue-green and a little murky.
        c = mix(c, c * vec3<f32>(0.35, 0.75, 0.85), frame.in_water * 0.7);
        d = to_display(c);
    }
    d = (d - 0.5) * contrast + 0.5;
    let grey = luminance(d);
    d = mix(vec3<f32>(grey), d, saturation * (1.0 - bad_weather() * 0.25));

    if vignette {
        let aspect = frame.resolution.x / frame.resolution.y;
        let off = (input.uv - 0.5) * vec2<f32>(aspect, 1.0);
        let r = length(off) / length(vec2<f32>(aspect, 1.0) * 0.5);
        d *= 1.0 - smoothstep(0.6, 1.15, r) * 0.28;
    }
    return vec4<f32>(to_linear(clamp(d, vec3<f32>(0.0), vec3<f32>(1.0))), 1.0);
}
