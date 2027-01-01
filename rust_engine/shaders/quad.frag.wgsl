@group(0) @binding(0) var tex: texture_2d<f32>;
@group(0) @binding(1) var tex_sampler: sampler;

const MAX_LIGHTS: u32 = 8u;
// Рамка эффекта перегрева/замерзания: 5 слоёв толщиной 6, 12, ... пикселей.
const VIGNETTE_LAYERS: u32 = 5u;
const VIGNETTE_SPIKE_STEP: f32 = 32.0;

struct Screen {
    size: vec4<f32>,              // xy — размер окна, z — число источников света
    night: vec4<f32>,             // rgb — цвет ночи, a — сила затемнения 0..1
    lights: array<vec4<f32>, 8>,  // x, y, радиус света в пикселях экрана
    vignette: vec4<f32>,          // rgb — цвет перегрева/замерзания, a — сила 0..1
    frost: vec4<f32>,             // x — 1.0 для замерзания (шипы ещё и сверху), y — масштаб интерфейса
}

@group(0) @binding(2) var<uniform> screen: Screen;

struct VertexOut {
    @builtin(position) position: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) color: vec4<f32>,
    @location(2) silhouette: f32,
}

// Слоистая рамка по краям экрана: те же 5 прямоугольников, что рисовал CPU.
fn vignette_border(pos: vec2<f32>, size: vec2<f32>, strength: f32) -> f32 {
    var acc = 0.0;
    for (var i = 0u; i < VIGNETTE_LAYERS; i = i + 1u) {
        let band = 6.0 * f32(i);
        let thickness = 6.0 + band;
        let opacity = strength * f32(VIGNETTE_LAYERS - i) / 10.0;
        var inside = false;
        if (pos.y >= band && pos.y < band + thickness) { inside = true; }
        if (pos.y >= size.y - thickness && pos.y < size.y) { inside = true; }
        if (pos.x >= band && pos.x < band + thickness) { inside = true; }
        if (pos.x >= size.x - thickness && pos.x < size.x) { inside = true; }
        if (inside) {
            acc = acc + opacity * (1.0 - acc);
        }
    }
    return acc;
}

// Зубчатые шипы у нижнего края (и у верхнего при замерзании).
fn vignette_spikes(pos: vec2<f32>, size: vec2<f32>, strength: f32, frost: bool) -> bool {
    let index = floor(pos.x / VIGNETTE_SPIKE_STEP);
    let height = (10.0 + ((index * 19.0) % 28.0)) * strength;
    let local = fract(pos.x / VIGNETTE_SPIKE_STEP);
    let shape = 1.0 - abs(local - 0.5) * 2.0;
    if (pos.y > size.y - height * shape) { return true; }
    if (frost && pos.y < height * shape) { return true; }
    return false;
}

// Ночное затемнение и эффект перегрева/замерзания считаются прямо в шейдере:
// вокруг костров темнота растворяется, а рамка эффекта не требует перерисовки
// геометрии на CPU — меняется только uniform при смене силы или цвета.
@fragment
fn fs_main(in: VertexOut) -> @location(0) vec4<f32> {
    let texel = textureSample(tex, tex_sampler, in.uv);
    let sampled = texel * in.color;
    // Тень повторяет форму спрайта: цвет берётся из цвета инстанса, а контур —
    // из альфы текстуры, поэтому силуэт совпадает с самим объектом.
    var rgb = sampled.rgb;
    if (in.silhouette > 0.5) {
        rgb = in.color.rgb;
    }
    let darkness = screen.night.a;
    if (darkness > 0.0) {
        var glow = 0.0;
        let count = min(u32(screen.size.z), MAX_LIGHTS);
        for (var index = 0u; index < count; index = index + 1u) {
            let light = screen.lights[index];
            let radius = max(light.z, 1.0);
            let t = clamp(1.0 - distance(in.position.xy, light.xy) / radius, 0.0, 1.0);
            glow = max(glow, t * t * (3.0 - 2.0 * t));
        }
        let factor = darkness * (1.0 - glow);
        rgb = mix(rgb, screen.night.rgb, factor);
    }
    let strength = screen.vignette.a;
    if (strength > 0.0) {
        // Размеры рамки заданы в точках интерфейса, а не в пикселях кадра.
        let ratio = max(screen.frost.y, 1.0);
        let pos = in.position.xy / ratio;
        let size = screen.size.xy / ratio;
        var acc = vignette_border(pos, size, strength);
        let frost = screen.frost.x > 0.5;
        if (vignette_spikes(pos, size, strength, frost)) {
            let spike = strength * 0.55;
            acc = acc + spike * (1.0 - acc);
        }
        if (acc > 0.0) {
            rgb = mix(rgb, screen.vignette.rgb, acc);
        }
    }
    return vec4<f32>(rgb, sampled.a);
}
