---
name: principle-find-why-before-removing
description: "Apply when about to delete, revert, disable, or simplify away code, config, or a process you did not write in this session, or when something looks redundant, odd, or obsolete."
user-invocable: false
---

# Find Why Before Removing

Chesterton's fence: learn why it is there before you take it down. Looking useless is not evidence that it is.

- **Look before you propose.** Read the change that added it, with pstack's **why** skill. Check that change reached the default branch.
- **Check what leans on it.** Callers, checkers, deployed copies, and side effects its name does not mention.
- **Ask if the reason still holds.** A workaround whose bug is fixed is superstition. Remove it and say what you checked.
- **Unknown means keep.** Say that no reason was found. Silence in the record is not permission.
- **Leave the answer behind.** If you keep it and the reason was hard to find, write it where the next reader will look.

This comes before pstack's subtract-before-you-add: find out why, then cut.

The test: can you say why it was added?
