-- Monitor setup (from monitors.conf).

-- GDK_SCALE must match the monitor scale below, or GTK apps double-scale.
hl.env("GDK_SCALE", "1")

-- Straight 1x setup for a low-resolution display (1080p).
hl.monitor({ output = "eDP-1", mode = "1920x1080@60", position = "auto", scale = 1 })

-- External displays mirror the laptop screen. Rules are inert until the output
-- is actually connected; the 840 G3 may expose its VGA port as DP-2 or VGA-1.
hl.monitor({ output = "DP-1",    mode = "preferred", position = "auto", scale = 1, mirror = "eDP-1" })
hl.monitor({ output = "DP-2",    mode = "preferred", position = "auto", scale = 1, mirror = "eDP-1" })
hl.monitor({ output = "VGA-1",   mode = "preferred", position = "auto", scale = 1, mirror = "eDP-1" })
