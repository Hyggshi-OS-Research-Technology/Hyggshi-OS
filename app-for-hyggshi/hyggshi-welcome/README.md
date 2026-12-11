# Hyggshi Welcome

Hyggshi Welcome is the first-run onboarding wizard for Hyggshi OS. It is a native Qt application with Qt 6/Qt 5 fallback support.

## Setup flow

1. Welcome
2. Profile (display name + custom avatar)
3. Network status
4. Appearance (theme + wallpaper)
5. Software (install profile, extra apps, optional Debian Testing)
6. Accessibility
7. System check
8. Update check
9. Hyggshi OS features
10. Ready

Everything is applied when the wizard finishes (**Get started**). **Skip**
finishes immediately with the current choices (theme, accessibility, profile)
but never installs software.

While apt/flatpak/chfn run, the wizard stays responsive and locks navigation;
the window cannot be closed mid-install. A single polkit prompt covers everything that needs root (account profile +
software install), and Welcome also works as root in a live session (no pkexec
needed).

There is deliberately **no Language & Keyboard step**: language and keyboard
layout are system-managed settings that follow one consistent path — the
Calamares installer applies locale + keyboard layout at install time
(`locale`/`keyboard` modules), and users change them afterwards in the
desktop's Region & Language / Input Sources settings. Welcome does not offer
its own selector and never overwrites the system's `input-sources`.

## Profile page

The Profile step sets the account's display name and avatar for the current
user (the login name is shown read-only and is not renamed by Welcome):

- The display name is pre-filled from the GECOS field and applied with
  `chfn` on finish (through `pkexec`; skipped silently without it).
- A custom avatar is any PNG/JPG/... image chosen from disk; without one, a
  deterministic colored "letter avatar" (initial of the display name) is
  used. The square-cropped image is written to `~/.face` / `~/.face.icon`
  and registered in `/var/lib/AccountsService/users/<name>` (`Icon=`,
  `SystemAccount=false`, merged without dropping other keys), which is what
  the login screen and user menus read.

## Accessibility page

| Option | Applied on finish |
| --- | --- |
| Reduce motion | `enable-animations` (GNOME, Cinnamon) — written both ways |
| Increase contrast | `high-contrast` (GNOME, Cinnamon), `HighContrast` GTK theme (MATE, XFCE) |
| Larger text | `text-scaling-factor` 1.25 (GNOME, Cinnamon), 120 dpi (XFCE); Welcome itself always follows the setting |

Contrast and larger text are only pushed when ticked; leaving them off never
overwrites a choice the user or installer already made. gsettings keys that do
not exist on the machine are skipped silently.

## Software page notes

- Profiles: **Full**, **Normal**, **Minimal**, **Custom**. `Normal` = FFmpeg, VLC,
  LibreOffice.
- On Debian, *Use Debian Testing packages* pins Testing for the ticked packages
  only. Before installing, the apt simulation is checked: if any already
  installed package outside the selection would be upgraded from Testing, the
  install is blocked (exit 42) and nothing changes. The "latest kernel / latest
  desktop" entries are only enabled when this option is on.
- *System's root apt repository* rewrites `/etc/apt/sources.list`. The old file
  is saved as `sources.list.hyggshi-bak` and restored if `apt-get update` fails.

## Persistence

User preferences are stored in:

```text
~/.config/hyggshi/welcome.conf
~/.config/hyggshi/theme.conf
```

The profile selection lives in `welcome.conf` under `profile/full_name` and
`profile/avatar`.

The first-run marker is:

```text
~/.config/hyggshi/welcome-shown
```

Set `HYGGSHI_WELCOME_FORCE=1` to run the wizard again without deleting the marker.

## Build

Requirements:

- CMake 3.16+
- C++17 compiler
- Qt 6 Widgets, or Qt 5 Widgets
- Optional: Qt LinguistTools (Vietnamese catalog)

Build:

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j$(nproc)
sudo cmake --install build
```

The update page only checks package availability and never installs packages or asks for administrator privileges. It understands `checkupdates` (Arch), `apt-get -s upgrade`, `dnf check-update` and `zypper list-updates` and reports how many packages can be updated. Network setup is delegated to the desktop's existing network tools.

## Language

The first page has a language list (**English** / **Tiếng Việt**). Switching
takes effect immediately, keeps the current page and every choice made so far,
and is remembered in `welcome.conf` (`ui/language`). It only changes the
wizard's own language; the SYSTEM language stays owned by the Calamares
`locale` module at install time and the desktop's Region & Language settings
afterwards.

Priority at start-up: `HYGGSHI_WELCOME_LANG=en|vi` (environment) > the saved
choice > English.

The `tr()` source strings in `src/*.cpp` are **English**. Vietnamese is served
by `hyggshi-welcome_vi.qm` (compiled by `lrelease` from
`translations/hyggshi-welcome_vi.ts`, installed to
`share/hyggshi/welcome/i18n`). The catalog is built only when Qt LinguistTools
is present (`qt6-l10n-tools` + `qt6-tools-dev` for Qt 6, `qttools5-dev-tools`
for Qt 5; installed best-effort by `app-for-hyggshi/welcome.sh`). Without it
the language list is hidden and the app stays English.

After changing any `tr()` text, refresh the catalog and translate the new
entries:

```bash
lupdate-qt6 src -ts translations/hyggshi-welcome_vi.ts -no-obsolete
```

## Autostart for new users

Hyggshi Welcome is installed to `/etc/xdg/autostart/hyggshi-welcome.desktop` and mirrored in `/etc/skel/.config/autostart/`. Both live users and newly created accounts automatically launch Welcome on their first login.

The application writes a marker file at `~/.config/hyggshi/welcome-shown` upon completing setup. If this marker exists, Welcome exits silently and will not show again. You can test or re-trigger it with:

```bash
HYGGSHI_WELCOME_FORCE=1 hyggshi-welcome
```
