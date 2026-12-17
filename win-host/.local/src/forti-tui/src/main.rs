//! forti-tui: FortiClient VPN state, connect and disconnect, for Raycast's "Forti VPN" (a Rex tile
//! through rex-solo.ps1). The state comes straight from Windows (status.rs, a poll a second); the
//! actions run forti-vpn.ps1 next to this exe, which prints one JSON object per line (`connect` /
//! `disconnect` / `cancel`). Enter does whichever of connect or disconnect fits the state; q, Esc
//! or Ctrl+C quit (cancelling a sign-in in progress). The window closes by itself once an action
//! has worked.

mod status;

use std::io::{BufRead, BufReader};
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::thread;
use std::time::{Duration, Instant};

use chrono::{Local, NaiveDateTime};
use ratatui::crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
use ratatui::layout::{Constraint, Layout};
use ratatui::style::{Color, Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::{Block, BorderType, Borders, Paragraph};
use ratatui::{DefaultTerminal, Frame};
use serde::Deserialize;

const CREATE_NO_WINDOW: u32 = 0x0800_0000;

// Iceberg dark
const FG: Color = Color::Rgb(0xc6, 0xc8, 0xd1);
const MUTED: Color = Color::Rgb(0x6b, 0x70, 0x89);
const BLUE: Color = Color::Rgb(0x84, 0xa0, 0xc6);
const GREEN: Color = Color::Rgb(0xb4, 0xbe, 0x82);
const ORANGE: Color = Color::Rgb(0xe2, 0xa4, 0x78);
const RED: Color = Color::Rgb(0xe2, 0x78, 0x78);
const SURFACE: Color = Color::Rgb(0x3a, 0x40, 0x59);

#[derive(Deserialize, Default, Clone)]
struct Msg {
    #[serde(rename = "type")]
    kind: String,
    state: Option<String>,
    tunnel: Option<String>,
    email: Option<String>,
    ip: Option<String>,
    since: Option<String>,
    rx: Option<i64>,
    tx: Option<i64>,
    message: Option<String>,
    number: Option<String>,
}

enum Source {
    Watch,
    Action,
}

#[derive(PartialEq, Clone, Copy)]
enum Kind {
    Connect,
    Disconnect,
}

struct Action {
    kind: Kind,
    child: Child,
    steps: Vec<String>,
    number: Option<String>,
    error: Option<String>,
    finished: Option<Instant>,
    ok: bool,
}

struct App {
    script: PathBuf,
    tx: Sender<(Source, Msg)>,
    status: Option<Msg>,
    action: Option<Action>,
    last_error: Option<String>,
}

fn backend(script: &PathBuf, arg: &str) -> std::io::Result<Child> {
    Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(script)
        .arg(arg)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
}

/// Forwards a child's JSON lines to the UI thread.
fn pump(child: &mut Child, tx: Sender<(Source, Msg)>, watch: bool) {
    let out = child.stdout.take().expect("piped stdout");
    thread::spawn(move || {
        for line in BufReader::new(out).lines().map_while(Result::ok) {
            let Ok(msg) = serde_json::from_str::<Msg>(line.trim()) else { continue };
            let src = if watch { Source::Watch } else { Source::Action };
            if tx.send((src, msg)).is_err() {
                break;
            }
        }
    });
}

impl App {
    fn start(&mut self, kind: Kind) {
        let arg = if kind == Kind::Connect { "connect" } else { "disconnect" };
        match backend(&self.script, arg) {
            Ok(mut child) => {
                pump(&mut child, self.tx.clone(), false);
                self.last_error = None;
                self.action = Some(Action { kind, child, steps: vec![], number: None, error: None, finished: None, ok: false });
            }
            Err(e) => self.last_error = Some(format!("powershell.exe: {e}")),
        }
    }

    fn state(&self) -> &str {
        self.status.as_ref().and_then(|s| s.state.as_deref()).unwrap_or("unknown")
    }

    fn busy(&self) -> bool {
        self.action.as_ref().is_some_and(|a| a.finished.is_none())
    }

    fn on_enter(&mut self) {
        if self.busy() {
            return;
        }
        match self.state() {
            "connected" => self.start(Kind::Disconnect),
            "disconnected" | "signing-in" => self.start(Kind::Connect),
            _ => {}
        }
    }

    /// Quitting mid-sign-in: stop the backend and close FortiClient's hidden sign-in window, which
    /// would otherwise sit there until FortiClient's own 5-minute timeout.
    fn on_quit(&mut self) {
        if let Some(a) = self.action.as_mut() {
            if a.finished.is_none() {
                let _ = a.child.kill();
                if a.kind == Kind::Connect {
                    if let Ok(mut c) = backend(&self.script, "cancel") {
                        let _ = c.wait();
                    }
                }
            }
        }
    }

    fn handle(&mut self, src: Source, msg: Msg) {
        match src {
            Source::Watch => self.status = Some(msg),
            Source::Action => {
                let Some(a) = self.action.as_mut() else { return };
                match msg.kind.as_str() {
                    "step" => a.steps.extend(msg.message),
                    "number" => a.number = msg.number,
                    "error" => {
                        a.error = msg.message.or(Some("failed".into()));
                        a.finished = Some(Instant::now());
                    }
                    "done" => {
                        a.ok = true;
                        a.finished = Some(Instant::now());
                        // the watcher polls every 2 s: show the new state right away
                        if let (Some(st), Some(s)) = (msg.state, self.status.as_mut()) {
                            s.state = Some(st);
                        }
                    }
                    _ => {}
                }
            }
        }
    }

    /// Close shortly after an action worked; stay after a failure so it can be read.
    fn should_close(&self) -> bool {
        self.action.as_ref().is_some_and(|a| a.ok && a.finished.is_some_and(|t| t.elapsed() > Duration::from_millis(1500)))
    }
}

fn bytes(n: i64) -> String {
    let n = n as f64;
    if n >= 1e9 {
        format!("{:.1} GB", n / 1e9)
    } else if n >= 1e6 {
        format!("{:.1} MB", n / 1e6)
    } else {
        format!("{:.0} KB", n / 1e3)
    }
}

fn uptime(since: &str) -> Option<String> {
    let t = NaiveDateTime::parse_from_str(since, "%Y-%m-%dT%H:%M:%S%.f").ok()?;
    let secs = (Local::now().naive_local() - t).num_seconds().max(0);
    Some(if secs >= 3600 { format!("{}h {:02}m", secs / 3600, secs / 60 % 60) } else { format!("{}m {:02}s", secs / 60, secs % 60) })
}

// 3x5 digits for the Authenticator number
const DIGITS: [[&str; 5]; 10] = [
    ["███", "█ █", "█ █", "█ █", "███"],
    ["  █", "  █", "  █", "  █", "  █"],
    ["███", "  █", "███", "█  ", "███"],
    ["███", "  █", "███", "  █", "███"],
    ["█ █", "█ █", "███", "  █", "  █"],
    ["███", "█  ", "███", "  █", "███"],
    ["███", "█  ", "███", "█ █", "███"],
    ["███", "  █", "  █", "  █", "  █"],
    ["███", "█ █", "███", "█ █", "███"],
    ["███", "█ █", "███", "  █", "███"],
];

fn big(number: &str) -> Vec<Line<'static>> {
    (0..5)
        .map(|row| {
            let s: String = number
                .chars()
                .filter_map(|c| c.to_digit(10))
                // double width: terminal cells are about twice as tall as wide
                .map(|d| DIGITS[d as usize][row].chars().flat_map(|c| [c, c]).collect::<String>())
                .collect::<Vec<_>>()
                .join("  ");
            Line::from(Span::styled(s, Style::new().fg(ORANGE)))
        })
        .collect()
}

fn draw(f: &mut Frame, app: &App) {
    let area = f.area();
    let block = Block::new()
        .borders(Borders::ALL)
        .border_type(BorderType::Rounded)
        .border_style(Style::new().fg(SURFACE))
        .title(Span::styled(" Forti VPN ", Style::new().fg(BLUE).add_modifier(Modifier::BOLD)));
    let inner = block.inner(area);
    f.render_widget(block, area);
    let [head, body, keys] = Layout::vertical([Constraint::Length(4), Constraint::Min(1), Constraint::Length(1)]).areas(inner.inner(ratatui::layout::Margin::new(1, 0)));

    // state
    let s = app.status.clone().unwrap_or_default();
    let (dot, label, color) = match app.state() {
        "connected" => ("●", "Connected", GREEN),
        "disconnected" => ("○", "Disconnected", MUTED),
        "signing-in" => ("◐", "Signing in", ORANGE),
        "no-forticlient" => ("✕", "FortiClient is not running", RED),
        _ => ("…", "Checking", MUTED),
    };
    let mut lines = vec![Line::from(vec![
        Span::styled(format!("{dot} {label}"), Style::new().fg(color).add_modifier(Modifier::BOLD)),
        Span::styled(format!("   {}", s.tunnel.as_deref().unwrap_or("")), Style::new().fg(MUTED)),
    ])];
    if app.state() == "connected" {
        let mut l = vec![Span::styled(s.ip.clone().unwrap_or_default(), Style::new().fg(FG))];
        if let Some(u) = s.since.as_deref().and_then(uptime) {
            l.push(Span::styled(format!("   up {u}"), Style::new().fg(MUTED)));
        }
        lines.push(Line::from(l));
        if let (Some(rx), Some(tx)) = (s.rx, s.tx) {
            lines.push(Line::from(Span::styled(format!("↓ {}   ↑ {}", bytes(rx), bytes(tx)), Style::new().fg(MUTED))));
        }
    } else if let Some(e) = s.email.as_deref() {
        lines.push(Line::from(Span::styled(e.to_string(), Style::new().fg(MUTED))));
    }
    f.render_widget(Paragraph::new(lines), head);

    // action progress
    let mut out: Vec<Line> = vec![];
    if let Some(a) = &app.action {
        for (i, step) in a.steps.iter().enumerate() {
            let last = i + 1 == a.steps.len() && a.finished.is_none();
            out.push(Line::from(vec![
                Span::styled(if last { "› " } else { "✓ " }, Style::new().fg(if last { BLUE } else { GREEN })),
                Span::styled(step.clone(), Style::new().fg(if last { FG } else { MUTED })),
            ]));
        }
        if let Some(n) = &a.number {
            if a.finished.is_none() {
                out.push(Line::default());
                out.push(Line::from(Span::styled("Enter this number in Authenticator:", Style::new().fg(FG))));
                out.push(Line::default());
                out.extend(big(n));
            }
        } else if a.kind == Kind::Connect && a.finished.is_none() && a.steps.len() >= 2 {
            out.push(Line::from(Span::styled("  approve on your phone when it asks", Style::new().fg(MUTED))));
        }
        if a.ok {
            let what = if a.kind == Kind::Connect { "Connected" } else { "Disconnected" };
            out.push(Line::from(Span::styled(format!("✓ {what}"), Style::new().fg(GREEN).add_modifier(Modifier::BOLD))));
        }
        if let Some(e) = &a.error {
            out.push(Line::from(Span::styled(format!("✕ {e}"), Style::new().fg(RED))));
            out.push(Line::from(Span::styled("  log: %LOCALAPPDATA%\\forti-vpn\\forti-vpn.log", Style::new().fg(MUTED))));
        }
    }
    if let Some(e) = &app.last_error {
        out.push(Line::from(Span::styled(format!("✕ {e}"), Style::new().fg(RED))));
    }
    f.render_widget(Paragraph::new(out), body);

    // keys
    let action = if app.busy() {
        None
    } else {
        match app.state() {
            "connected" => Some("disconnect"),
            "disconnected" | "signing-in" => Some("connect"),
            _ => None,
        }
    };
    let key = |k: &str, what: &str| vec![Span::styled(k.to_string(), Style::new().fg(BLUE)), Span::styled(format!(" {what}"), Style::new().fg(MUTED))];
    let mut spans = vec![];
    if let Some(a) = action {
        spans.extend(key("enter", a));
        spans.push(Span::styled("  ·  ", Style::new().fg(SURFACE)));
    }
    spans.extend(key("q", if app.busy() { "cancel" } else { "quit" }));
    f.render_widget(Paragraph::new(Line::from(spans)), keys);
}

fn run(term: &mut DefaultTerminal, app: &mut App, rx: &Receiver<(Source, Msg)>) -> std::io::Result<()> {
    loop {
        while let Ok((src, msg)) = rx.try_recv() {
            app.handle(src, msg);
        }
        if app.should_close() {
            return Ok(());
        }
        term.draw(|f| draw(f, app))?;
        if event::poll(Duration::from_millis(100))? {
            if let Event::Key(k) = event::read()? {
                if k.kind != KeyEventKind::Press {
                    continue;
                }
                let ctrl_c = k.modifiers.contains(KeyModifiers::CONTROL) && k.code == KeyCode::Char('c');
                match k.code {
                    _ if ctrl_c => break,
                    KeyCode::Char('q') | KeyCode::Esc => break,
                    KeyCode::Enter | KeyCode::Char(' ') => app.on_enter(),
                    _ => {}
                }
            }
        }
    }
    app.on_quit();
    Ok(())
}

fn main() -> std::io::Result<()> {
    let script = std::env::current_exe()?.with_file_name("forti-vpn.ps1");
    if !script.exists() {
        eprintln!("{} is missing", script.display());
        std::process::exit(1);
    }
    // --status: the state once, as one line, without the UI (for checks and scripts)
    if std::env::args().any(|a| a == "--status") {
        let t = Instant::now();
        let s = status::poll();
        let since = if s.state == "connected" { status::since() } else { None };
        println!(
            "state={} ip={} since={} rx={} tx={} email={} ({} ms)",
            s.state,
            s.ip.unwrap_or_default(),
            since.unwrap_or_default(),
            s.rx.unwrap_or_default(),
            s.tx.unwrap_or_default(),
            status::email().unwrap_or_default(),
            t.elapsed().as_millis()
        );
        return Ok(());
    }
    let (tx, rx) = channel();
    let watch = tx.clone();
    thread::spawn(move || {
        let email = status::email();
        let mut since: Option<String> = None;
        loop {
            let s = status::poll();
            // the IKE log only changes on a (re)connect: read it when the tunnel shows up
            if s.state == "connected" {
                if since.is_none() {
                    since = status::since();
                }
            } else {
                since = None;
            }
            let msg = Msg {
                kind: "state".into(),
                state: Some(s.state),
                tunnel: Some(status::TUNNEL.into()),
                email: email.clone(),
                ip: s.ip,
                since: since.clone(),
                rx: s.rx,
                tx: s.tx,
                ..Default::default()
            };
            if watch.send((Source::Watch, msg)).is_err() {
                break;
            }
            thread::sleep(Duration::from_secs(1));
        }
    });
    let mut app = App { script, tx, status: None, action: None, last_error: None };

    let mut term = ratatui::init();
    let res = run(&mut term, &mut app, &rx);
    ratatui::restore();
    res
}
