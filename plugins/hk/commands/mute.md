---
description: Mute the hk Stop check for this session. Use only after it blocked you on something your work didn't cause and that doesn't apply to this task, with a one-line reason as args.
argument-hint: "[reason]"
---

A hook does the muting, and its message says whether it worked. If a hook message says the Stop check is muted, tell the user you muted it and why. If there is no hook message, nothing was muted: tell the user that, and that they can type `/hk:mute` or check that the plugin's hooks are enabled. Do not try to mute it any other way.
