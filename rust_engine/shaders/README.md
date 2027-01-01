# Шейдеры движка

`quad.vert.wgsl` и `quad.frag.wgsl` — исходники, `quad.vert.spv` и `quad.frag.spv` —
скомпилированный SPIR-V, который вшивается в `renderer.rs` (`include_bytes!`).

Фрагментный шейдер рисует спрайты и землю, а заодно применяет ночное затемнение:
в uniform-блоке `Screen` лежат цвет ночи с силой затемнения (`night`) и до восьми
кругов света от костров (`lights`), вокруг которых темнота плавно растворяется.

Фрагментный шейдер также рисует рамку эффекта перегрева/замерзания: в том же
uniform-блоке `Screen` поля `vignette` (rgb цвета рамки и сила 0..1) и `frost`
(x = 1 для замерзания — зубчатые шипы появляются ещё и сверху; y — масштаб
интерфейса, во столько раз крупнее рисуется рамка). Геометрия на
CPU не создаётся вовсе: uniform обновляется только при изменении силы, цвета,
признака замерзания или масштаба, а сама рамка считается попиксельно на GPU.

## Пересборка SPIR-V

SPIR-V собран крейтом `naga` 31 (`wgsl-in` + `spv-out`) с опциями по умолчанию:

```bash
cargo new --bin /tmp/spvgen && cd /tmp/spvgen
cargo add naga --features wgsl-in,spv-out
```

```rust
use std::fs;
fn main() {
    for (stage, name) in [("vert", "quad.vert"), ("frag", "quad.frag")] {
        let source = fs::read_to_string(format!("{name}.wgsl")).unwrap();
        let module = naga::front::wgsl::parse_str(&source).unwrap();
        let mut validator = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::empty(),
        );
        let info = validator.validate(&module).unwrap();
        let entry = if stage == "vert" { "vs_main" } else { "fs_main" };
        let pipeline = naga::back::spv::PipelineOptions {
            shader_stage: if stage == "vert" { naga::ShaderStage::Vertex } else { naga::ShaderStage::Fragment },
            entry_point: entry.to_owned(),
        };
        let words = naga::back::spv::write_vec(&module, &info, &naga::back::spv::Options::default(), Some(&pipeline)).unwrap();
        let mut bytes = Vec::new();
        for word in words {
            bytes.extend_from_slice(&word.to_le_bytes());
        }
        fs::write(format!("{name}.spv"), bytes).unwrap();
    }
}
```

Запуск: `cargo run --release` из `/tmp/spvgen`, скопировав туда `.wgsl`-файлы;
готовые `.spv` положить обратно в `rust_engine/shaders/` и пересобрать движок
(`bash bin/build-rust-engine`).
