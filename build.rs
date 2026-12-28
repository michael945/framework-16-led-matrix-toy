fn main() {
    println!("cargo:rerun-if-changed=assets/app.ico");

    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }

    let mut res = winresource::WindowsResource::new();
    res.set_icon("assets/app.ico")
        .set("ProductName", "Framework 16 LED Matrix Controller")
        .set(
            "FileDescription",
            "Framework Laptop 16 LED Matrix Windows Controller",
        )
        .set("OriginalFilename", "framework-16-led-matrix.exe")
        .set("InternalName", "framework-16-led-matrix");

    if let Err(err) = res.compile() {
        if cfg!(windows) {
            panic!("Failed to compile Windows resources: {err}");
        } else {
            println!("cargo:warning=Skipping Windows resource embedding on non-Windows host: {err}");
        }
    }
}
