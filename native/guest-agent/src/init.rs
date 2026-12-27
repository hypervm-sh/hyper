use std::io;
use std::path::Path;
use std::time::Duration;

use nix::mount::{mount, MsFlags};

// As PID 1 nothing else mounts these; exec'd programs need /proc and /dev.
pub fn setup() -> io::Result<()> {
    const WORKING_SET_TTL: Duration = Duration::from_secs(1);

    let none: Option<&str> = None;
    let mounts = [
        ("proc", "/proc", "proc"),
        ("sysfs", "/sys", "sysfs"),
        ("devtmpfs", "/dev", "devtmpfs"),
    ];
    for (src, target, fstype) in mounts {
        std::fs::create_dir_all(target).ok();
        // Best-effort: a rootfs that already has one mounted (or lacks the dir)
        // must not abort the agent; a missing /proc only degrades exec'd tools.
        let _ = mount(Some(src), target, Some(fstype), MsFlags::empty(), none);
    }
    let _ = std::fs::read("/proc/net/pnp").and_then(|pnp| {
        let _ = std::fs::remove_file("/etc/resolv.conf");
        std::fs::write("/etc/resolv.conf", pnp)
    });
    let lru_gen = Path::new("/sys/kernel/mm/lru_gen");
    let _ = std::fs::write(
        lru_gen.join("min_ttl_ms"),
        WORKING_SET_TTL.as_millis().to_string(),
    );
    let _ = std::fs::write(lru_gen.join("enabled"), "y");
    Ok(())
}
