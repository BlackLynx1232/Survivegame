struct Screen {
    size: vec4<f32>,
}

@group(0) @binding(2) var<uniform> screen: Screen;

struct VertexOut {
    @builtin(position) position: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) color: vec4<f32>,
    @location(2) silhouette: f32,
}

@vertex
fn vs_main(
    @builtin(vertex_index) vertex_index: u32,
    @location(0) rect: vec4<f32>,
    @location(1) uv_rect: vec4<f32>,
    @location(2) color: vec4<f32>,
    @location(3) rotation: f32,
    @location(4) shadow: vec3<f32>,
) -> VertexOut {
    var corners = array<vec2<f32>, 6>(
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 0.0), vec2<f32>(0.0, 1.0),
        vec2<f32>(1.0, 0.0), vec2<f32>(1.0, 1.0), vec2<f32>(0.0, 1.0),
    );
    let corner = corners[vertex_index];
    let local = vec2<f32>((corner.x - 0.5) * rect.z, (corner.y - 0.5) * rect.w);
    // Тень-силуэт: сдвиг пропорционален высоте спрайта над основанием (низ не
    // смещается, верх уходит вдоль направления тени). shadow.xy — сдвиг вершины,
    // shadow.z — признак тени для фрагментного шейдера.
    let height = max(rect.w, 0.0001);
    let lift = (rect.w * 0.5 - local.y) / height;
    let sheared = local + vec2<f32>(shadow.x * lift, shadow.y * lift);
    let c = cos(rotation);
    let s = sin(rotation);
    let rotated = vec2<f32>(sheared.x * c - sheared.y * s, sheared.x * s + sheared.y * c);
    let center = vec2<f32>(rect.x + rect.z * 0.5, rect.y + rect.w * 0.5);
    let pos = center + rotated;
    var out: VertexOut;
    // Экранные координаты (y вниз) переводятся в NDC с инверсией оси Y.
    out.position = vec4<f32>(pos.x / screen.size.x * 2.0 - 1.0,
                             1.0 - pos.y / screen.size.y * 2.0,
                             0.0, 1.0);
    out.uv = vec2<f32>(uv_rect.x + (uv_rect.z - uv_rect.x) * corner.x,
                       uv_rect.y + (uv_rect.w - uv_rect.y) * corner.y);
    out.color = color;
    out.silhouette = shadow.z;
    return out;
}
