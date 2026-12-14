fn main() {
    println!("cargo:rerun-if-changed=native/mob_ai.c");
    println!("cargo:rerun-if-changed=native/mob_ai.h");
    println!("cargo:rerun-if-changed=native/boat.c");
    println!("cargo:rerun-if-changed=native/boat.h");
    cc::Build::new()
        .file("native/mob_ai.c")
        .file("native/boat.c")
        .std("c11")
        .warnings(true)
        .extra_warnings(true)
        .compile("mob_ai");
}
