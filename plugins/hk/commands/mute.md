---
description: Stop the hk check from blocking for the rest of this session
disable-model-invocation: true
---

The hk plugin's `UserPromptSubmit` hook handles `/hk:mute` before it reaches you, so reading this means the hook did not run. Tell the user that nothing changed, and that they can type `/hk:mute` in full or check that the plugin's hooks are enabled. Do not try to do it yourself.
