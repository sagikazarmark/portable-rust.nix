#[no_mangle]
pub extern "C" fn probe_pid() -> u32 {
    std::process::id()
}
