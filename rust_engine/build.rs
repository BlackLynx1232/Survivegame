// В C собирается только низкоуровневая логика ИИ (native/mob_ai.c):
// решения мобов, локальная навигация и избегание огня с весами из Python.
// Игровые правила, симуляция и рендеринг — в Rust (src/).
fn main() {
    println!("cargo:rerun-if-changed=native/mob_ai.c");
    println!("cargo:rerun-if-changed=native/mob_ai.h");
    cc::Build::new()
        .file("native/mob_ai.c")
        .std("c11")
        .warnings(true)
        .extra_warnings(true)
        .compile("mob_ai");
}
