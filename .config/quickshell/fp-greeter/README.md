# fp greeter (Quickshell + greetd)

`shell.qml` is a port of `reference/index.html`. `reference/greeter-idle.png` is
the target look. The QML has only been syntax-checked, never run.

## Preview first
    qs -p .
Without greetd it runs as a preview: password 1234, power buttons do nothing,
Ctrl+Q quits. Compare with the reference screenshot and fix differences.

## Before installing
- Set `user` and `sessions` at the top of `shell.qml`. Check both commands exist.
- Needs Qt 6.6 or newer (Shape.CurveRenderer), Quickshell with greetd support, greetd.
- Keep a way back: a root TTY, and the current login config saved.

## Install (ask the user before changing system login)
1. Copy this folder to `/etc/greetd/fp-greeter`, readable by the greeter user.
2. Run it inside a compositor with layer-shell, e.g. a minimal Hyprland config
   that runs `qs -p /etc/greetd/fp-greeter` once and exits Hyprland when it
   quits. Check the config syntax for the installed Hyprland version.
3. Point `command` in `/etc/greetd/config.toml` at that Hyprland config.

## Differences from the HTML
The clock font choice is not saved between boots. The wake-up reveal is a plain
fade. The focus rings and grid were removed on purpose.
