//! The VPN state straight from Windows, no PowerShell: the tunnel's adapter (GetAdaptersAddresses,
//! which also lists the hidden one), its traffic (GetIfEntry2), FortiTray's and the sign-in
//! window's presence (FindWindow / EnumWindows), and when it came up (the IKE log). A poll takes a
//! few milliseconds; `forti-vpn.ps1 status` needs about two seconds.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::PathBuf;

use windows_sys::Win32::Foundation::{BOOL, HWND, LPARAM, NO_ERROR, ERROR_BUFFER_OVERFLOW};
use windows_sys::Win32::NetworkManagement::IpHelper::{
    GetAdaptersAddresses, GetIfEntry2, GAA_FLAG_INCLUDE_ALL_INTERFACES, IP_ADAPTER_ADDRESSES_LH, MIB_IF_ROW2,
};
use windows_sys::Win32::NetworkManagement::Ndis::IfOperStatusUp;
use windows_sys::Win32::Networking::WinSock::{AF_INET, AF_UNSPEC, SOCKADDR_IN};
use windows_sys::Win32::Security::Authentication::Identity::{GetUserNameExW, NameUserPrincipal};
use windows_sys::Win32::UI::WindowsAndMessaging::{EnumWindows, FindWindowW, GetWindowTextW};

pub const TUNNEL: &str = "SMX-REM-VPN-SMX";
const ADAPTER_DESCRIPTION: &str = "Fortinet VPN-V";
const AUTH_TITLE: &str = "FortiClient VPN Authentication";
const LOG_DIR: &str = r"C:\Program Files\Fortinet\FortiClient\logs\trace";

#[derive(Clone, Default)]
pub struct Status {
    pub state: String,
    pub ip: Option<String>,
    pub rx: Option<i64>,
    pub tx: Option<i64>,
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

unsafe fn from_wide(p: *const u16) -> String {
    if p.is_null() {
        return String::new();
    }
    let mut n = 0;
    while *p.add(n) != 0 {
        n += 1;
    }
    String::from_utf16_lossy(std::slice::from_raw_parts(p, n))
}

struct Adapter {
    up: bool,
    index: u32,
    ip: Option<String>,
}

/// The tunnel's adapter; FortiClient names it per connect ("SMX-REM-VPN-SMX" or
/// "SMX-REM-VPN-SMX # 1"), so by prefix. An up one wins.
fn adapter() -> Option<Adapter> {
    let mut size: u32 = 16 * 1024;
    let mut buf: Vec<u64> = Vec::new(); // u64: the struct needs 8-byte alignment
    unsafe {
        loop {
            buf.resize((size as usize).div_ceil(8), 0);
            let r = GetAdaptersAddresses(
                AF_UNSPEC as u32,
                GAA_FLAG_INCLUDE_ALL_INTERFACES,
                std::ptr::null(),
                buf.as_mut_ptr() as *mut IP_ADAPTER_ADDRESSES_LH,
                &mut size,
            );
            if r == ERROR_BUFFER_OVERFLOW {
                continue;
            }
            if r != NO_ERROR {
                return None;
            }
            break;
        }
        let mut best: Option<Adapter> = None;
        let mut p = buf.as_ptr() as *const IP_ADAPTER_ADDRESSES_LH;
        while !p.is_null() {
            let a = &*p;
            let name = from_wide(a.FriendlyName);
            let desc = from_wide(a.Description);
            if desc.starts_with(ADAPTER_DESCRIPTION) && name.starts_with(TUNNEL) {
                let mut ip = None;
                let mut u = a.FirstUnicastAddress;
                while !u.is_null() {
                    let sa = (*u).Address.lpSockaddr;
                    if !sa.is_null() && (*sa).sa_family == AF_INET {
                        let b = (*(sa as *const SOCKADDR_IN)).sin_addr.S_un.S_addr.to_ne_bytes();
                        ip = Some(format!("{}.{}.{}.{}", b[0], b[1], b[2], b[3]));
                        break;
                    }
                    u = (*u).Next;
                }
                let this = Adapter { up: a.OperStatus == IfOperStatusUp, index: a.Anonymous1.Anonymous.IfIndex, ip };
                if this.up || best.is_none() {
                    best = Some(this);
                }
                if best.as_ref().is_some_and(|b| b.up) {
                    break;
                }
            }
            p = a.Next;
        }
        best
    }
}

fn traffic(index: u32) -> Option<(i64, i64)> {
    unsafe {
        let mut row: MIB_IF_ROW2 = std::mem::zeroed();
        row.InterfaceIndex = index;
        (GetIfEntry2(&mut row) == NO_ERROR).then(|| (row.InOctets as i64, row.OutOctets as i64))
    }
}

fn tray_running() -> bool {
    let class = wide("#32770");
    let title = wide("FortiTray Desktop");
    unsafe { !FindWindowW(class.as_ptr(), title.as_ptr()).is_null() }
}

unsafe extern "system" fn find_auth(h: HWND, found: LPARAM) -> BOOL {
    let mut buf = [0u16; 256];
    let n = GetWindowTextW(h, buf.as_mut_ptr(), buf.len() as i32);
    if n > 0 && String::from_utf16_lossy(&buf[..n as usize]).starts_with(AUTH_TITLE) {
        *(found as *mut bool) = true;
        return 0;
    }
    1
}

fn signing_in() -> bool {
    let mut found = false;
    unsafe { EnumWindows(Some(find_auth), &mut found as *mut bool as LPARAM) };
    found
}

/// The tunnel's IKE log: iked_parent_<tunnel><id>_1.log (not the _error one).
fn ike_log() -> Option<PathBuf> {
    let prefix = format!("iked_parent_{TUNNEL}");
    std::fs::read_dir(LOG_DIR)
        .ok()?
        .filter_map(Result::ok)
        .filter(|e| {
            let n = e.file_name().to_string_lossy().to_string();
            n.starts_with(&prefix) && n.ends_with(".log") && !n.contains("_error")
        })
        .max_by_key(|e| e.metadata().and_then(|m| m.modified()).ok())
        .map(|e| e.path())
}

/// When the tunnel came up: its last "Dns configuring" line ("[2026-12-17 11:57:19.98 UTC+02:00] ...").
/// The log grows to megabytes; its tail is enough.
pub fn since() -> Option<String> {
    let mut f = File::open(ike_log()?).ok()?;
    let len = f.metadata().ok()?.len();
    f.seek(SeekFrom::Start(len.saturating_sub(512 * 1024))).ok()?;
    let mut bytes = Vec::new();
    f.read_to_end(&mut bytes).ok()?;
    let text = String::from_utf8_lossy(&bytes);
    let line = text.lines().rev().find(|l| l.contains("Dns configuring"))?;
    let stamp = line.strip_prefix('[')?.get(..19)?; // 2026-12-17 11:57:19
    Some(stamp.replace(' ', "T"))
}

/// The Entra sign-in name (user principal name), shown while disconnected.
pub fn email() -> Option<String> {
    let mut buf = [0u16; 512];
    let mut n = buf.len() as u32;
    unsafe { (GetUserNameExW(NameUserPrincipal, buf.as_mut_ptr(), &mut n) != 0).then(|| String::from_utf16_lossy(&buf[..n as usize])) }
}

pub fn poll() -> Status {
    if !tray_running() {
        return Status { state: "no-forticlient".into(), ..Default::default() };
    }
    match adapter() {
        Some(a) if a.up => {
            let t = traffic(a.index);
            Status { state: "connected".into(), ip: a.ip, rx: t.map(|t| t.0), tx: t.map(|t| t.1) }
        }
        _ if signing_in() => Status { state: "signing-in".into(), ..Default::default() },
        _ => Status { state: "disconnected".into(), ..Default::default() },
    }
}
