fn main() -> eframe::Result {
    for arg in std::env::args().skip(1) {
        if arg == "--version" || arg == "-V" {
            println!("trace-linux {}", env!("CARGO_PKG_VERSION"));
            return Ok(());
        }
    }
    trace_linux::run()
}
