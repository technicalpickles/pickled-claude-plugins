---
name: design-in-stages
description: Use when making something visual whose look or flow isn't decided yet (an interactive demo, animated explainer, game-like view, illustrated or story-driven page), when a prototype settled layout, style and motion all at once and nobody can say why it wins, or when the user wants to review a design from start to end or asks which page a piece of feedback belongs on. Works through purpose, story, storyboard, layout, motion, mood, cast and build one decision at a time, and sends each comment to the earliest page that owns it. Skip for restyling one component or building from an approved design.
---

# Design in stages

Settle one decision at a time, each with the cheapest drawing that can answer it. A change to a grey box takes minutes. The same change after the art is painted means a repaint.

For a single open question (which of three layouts?), skip the stages: build throwaway variants of that one thing and pick.

## The stages

| Stage | The question | Make | Don't show yet |
|---|---|---|---|
| 1. Purpose | Who is this for, and what do they leave with? | One sentence | Anything visual |
| 2. Story | What happens, in what order, and why does it matter? | Text cards | Pictures |
| 3. Storyboard | What does the viewer see at each step, first screen and ending included? | One rough wireframe strip, in order | Color, real art, exact positions |
| 4. Layout | Where does everything sit, wide and on a phone? | 6 to 10 thumbnails, then grey boxes for the best few | Color, movement |
| 5. Motion | What moves, when, and who controls the pace? | The grey boxes, moving | Art, character detail |
| 6. Mood | What does it feel like? | The same frame painted about three ways | New layout ideas |
| 7. Cast | How does each character look and move? | Every character and action, looping, a few versions each | The full scene |
| 8. Build | Does it all hold together? | The real thing | |

Drop stages that have no question in them. A page with no characters has no cast. Don't drop one because the next looks more fun: say which you're skipping and why. **Cast comes before painting the full scene.** Grey boxes settle timing and say nothing about how a character walks or carries things.

If the story claims real events, check every claim against the source (logs, history, pull requests) at stage 2. A wrong fact found at stage 8 changes every page.

## Running a stage

1. Write the question at the top of the page.
2. Make about three real options. Show them side by side **at the same moment**, so only one thing differs.
3. Let the user react before you recommend. Say what each option gives up, then ask, and stop there: no "I'd go with", no favorite marked. This holds even where you'd normally recommend, because a pick from you anchors theirs. Recommend once they've reacted, or if they ask.
4. Write one line on why the pick won. Keep the rejects, marked as rejects and out of the main flow.
5. Look back: did this stage settle something an earlier page still shows the old way, or leave vague? Fix that page now.
6. Say what the next stage is and what it will decide.

One stage at a time, in questions too. At the purpose stage ask who it's for and what they leave with, and save the events for story and the hair color for cast. Don't start the next stage because this one is waiting on an answer.

## One page per stage

Give each stage its own page with a stable link, and keep using it. New options go on the stage's existing page, never on a new side page, so there is one place to comment.

Put this at the top of every page:

```
3. Storyboard: what you see at each step
Comment here on: the order, what's missing, what each step says.
Somewhere else: where things sit -> Layout. Timing -> Motion. Colors -> Mood.
```

Each page keeps its own drawing style. Painted mockups on a wireframe page draw comments about paint, and soon nobody knows where a new idea goes.

## Where feedback goes

**Fix a comment on the earliest page that owns it, wherever it was left.** "Why is that person outside?" on the finished build may be a story problem, and patching the build leaves the story wrong.

For each comment, ask which stage's question it answers. New ideas follow the same rule: a new opening screen starts on the storyboard even when the build already exists.

Then carry the fix forward only as far as it's useful:

- **Before the build:** the owning page and the pages directly before and after it. Later pages get redrawn when you reach them.
- **Once a build exists:** the owning page and the build.
- **Not the whole chain,** unless the user asks. It's slow, and most of it gets redrawn anyway.

When a comment is ambiguous, say which page you think owns it and what you took it to mean.

## Keep it cheap to change

- Put words, order and timing in a data file, apart from the drawing code, as soon as the motion stage starts. Wording changes then never touch the art.
- When the user is choosing between many small versions (the cast especially), give the page pick buttons, a notes box and a "Copy my picks" button that produces text to paste back. Include "none of these".
- Commit from the first page. Design files in an ignored scratch folder have no history to go back to.
- Check moving pages with the `check-animation` skill, not single screenshots.

## Mistakes to catch

| What you're about to do | Do this instead |
|---|---|
| Build a polished first version to "get a reaction" | Ask the stage 1 question |
| Fix it where the comment was left | Find the page that owns it |
| Make a separate page for a few new options | Add them to the stage that owns them |
| Update every page after one comment | The owner and its neighbors, or the owner and the build |
| Ask "which do you like?" with your favorite marked | Show options evenly, recommend after they react |
| Start painting because motion is approved | Has the cast been reviewed? |
