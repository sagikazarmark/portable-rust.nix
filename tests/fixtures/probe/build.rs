fn main() {
    // This must run even when the target needs a different loader.
    assert!(cfg!(feature = "probe") && !cfg!(feature = "unused"));
    println!(
        "cargo:rustc-env=PROBE_TARGET={}",
        std::env::var("TARGET").unwrap()
    );
}
