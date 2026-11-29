# Design

The notch should feel like part of the Mac: black, quiet, and fast. It only asks for attention when an agent needs you.

## Principles

1. **Quiet by default.** With nothing running, the closed notch is the hardware notch plus Nib, sitting still in a small left wing. Nothing moves.
2. **One accent.** Coral means "needs you". Nothing else is coral (the diff's red/green and the command's amber operators are syntax, not accent).
5. **Something to love looking at.** Nib, the mascot, the glow and the charts exist so the notch is pleasant to glance at, not just functional. Delight never costs idle CPU.
3. **Never steal focus.** The panel is non-activating and never becomes key. Requests don't pop the panel open; they show in the closed notch, and you hover to act.
4. **Motion explains state.** Animations show what changed (opening, a new request, work in progress). Nothing moves for decoration.

## Color

| Token | Value | Use |
|---|---|---|
| Surface | `#000000` | Notch body. It must be true black to merge with the hardware notch. |
| Card | white at 7% | Request cards. |
| Inset | white at 6% | Command/plan boxes, unselected options. |
| Hover | white at 8% | Row hover. |
| Primary text | white | Project names, question text. |
| Secondary | white at 50% | Branch, task, labels. |
| Tertiary | white at 30-35% | Relative times, reset times. |
| Coral | `rgb(255, 115, 97)` | Waiting: dots, counts, waiting text, scrolling name. |
| Green | system green | Working spinner. |
| Diff add / del | `rgb(89, 217, 128)` / `rgb(255, 107, 107)`, rows tinted at 13% | Edit/Write previews. |
| Shell operators | `rgb(255, 199, 102)` | `&&`, `|`, `;`, `>` in Bash cards. Strings use the diff green, flags white at 55%. |

Primary button: white pill, black text. Secondary: white-12% pill, white text.

## Type

System font (SF Pro). Sizes: 11 pt body, 12 pt for project names and question text, 13 pt rounded semibold for the header title, 10 pt for limits and option descriptions, 26 pt rounded semibold for the token total. **All numbers use SF Pro Rounded with tabular (monospaced) digits** so they read friendly and don't jitter. Command and diff text are monospaced (11 / 10.5 pt).

## Shape

- Notch body: concave "ears" at the top corners (6 pt closed, 14 pt open) and a rounded bottom (10 pt closed, 22 pt open). See `NotchShape`.
- Cards 14 pt radius, insets 8 pt, rows 10 pt, buttons full pill.
- Open panel width: 460 pt content plus ears.

## States

### Closed

- Nothing running: hardware-notch size, nothing drawn.
- Kept awake: a tiny white mug with two wisps of steam rising and fading in the left wing (Core Animation), and the header says "kept awake by Amphetamine".
- Nib: always in the left wing (22 pt), wearing the day's outfit and showing the same mood as the panel header. Drawn still, never animated (a SwiftUI canvas there would tick forever); it redraws when the mood changes and once a minute.
- Activity: Nib (and the mug) sit in the left wing; the green spinner and the working count sit in the right wing, before any name. The shape is symmetric, so both wings take the wider side's width (left: 38 pt, +17 for the mug; right: +30 for the spinner, 130 with a name). Right: when a turn has finished and you haven't opened that session, the wing widens and its name scrolls in white ("resumora is done"), with a count when there are several and a white check. White, not coral: coral asks for a decision, white says it's your turn. A finished turn stays flagged (like herdr's "Finished") until you click its row, prompt it again, or clear it; opening the panel doesn't count. A waiting request takes the wing over.
- Someone waits: wings grow to 130 pt. Right wing scrolls "<project> needs you" in coral, then the waiting count and a pulsing coral dot. A soft coral glow spills down from the notch onto the screen, breathing between 50% and 100% every 1.5 s.

### Open

Top to bottom: closed bar, request cards (see below), the header (Nib plus a one-line summary such as "2 agents need you" / "3 sessions"), (oldest first, two at a time, then a coral "+N more waiting" line), session rows (6 visible, the rest scroll) or token history, then the footer with 5-hour and weekly limits and the history toggle.

Rows are ordered waiting first, then newest session first. They don't reorder on activity, so a row never jumps away from the pointer.

### Rows (44 pt)

Line 1: status mark inside a hairline context ring (how full the context window is; white, coral from 80%), project (semibold), worktree (with icon, only for linked worktrees), branch, subagent count ("2 in background" once the turn has ended), context % in coral at 80% or more, then time: working or waiting count up from when the prompt was sent; done shows the time it finished (static, like Claude Code's "done 6:19 PM").
Line 2: coral waiting text, or the current activity with the task dimmed after it, or the task.

Status marks: green spinner = working, pulsing coral dot = waiting, white check = done (bright while not yet opened, 35% once opened). Not-yet-opened finished rows sort above opened ones. Hovering a row swaps its time for a small ✕ that removes it from the list.

### Request cards

- Permission, file edits (Edit, MultiEdit, Write, NotebookEdit): the file name with +N / −N counts, then a red/green line diff with 2 lines of context and ⋯ for skipped lines, scrolling up to 210 pt.
- Permission, Bash: the command with light syntax coloring (command names bold white, flags dim, strings green, operators amber) and the agent's description underneath.
- Other permissions: the main argument in a monospaced box. All permission cards: In terminal / Deny / Approve.
- Plan: the plan (headings bold, inline markdown) in a scrolling box up to 200 pt. In terminal / Keep planning / Approve.
- Question: question text, options as full-width buttons with descriptions. A single single-choice question sends on click; otherwise select and press Send.

## Motion

- **Open, in two beats:** the shape springs to its final size (response 0.4, damping 0.82), then the content fades in and slides down 6 pt (0.2 s ease-out, 0.13 s delay).
- **Close, the same played backwards:** the content fades out (0.07 s), then the shape springs shut (response 0.3, damping 0.92, 0.05 s delay).
- Wing width and panel height changes use the shared spring (response 0.36, damping 0.8).
- Working: spinner, 0.9 s per turn, linear. Waiting: coral dot pulses between 100% and 30% opacity, 0.8 s.
- Activity lines shimmer: a band of white light sweeps across the text every 2.4 s.
- Sparkline draws itself in left to right (0.9 s ease-out) and ends in a glowing dot at "now". Heatmap squares pop in with a tiny stagger.
- Spinner, pulse, glow and scrolling name are Core Animation layers (`UI/Ambient.swift`) so they cost almost no CPU while the notch sits closed.
- Looping animations run at most 30 fps and stop entirely when not visible.
- Scrolling name: 26 pt/s, 20 pt gap between repeats, edges faded. It only scrolls if the text overflows; text that fits is right-aligned and not faded.

## Interaction

- **Hover intent:** opens after the pointer rests in the notch zone (notch width + 40 pt, notch height + 8 pt) for about 90 ms, or immediately when pushed to the top edge. Passing through doesn't open it. Clicking the closed notch opens it immediately.
- **Close:** after about 180 ms outside the panel plus 16 pt of slack.
- Clicking a row jumps to that session's terminal.
- Sounds: Ping for a new request or question, Glass when a session finishes. Can be turned off from the menu bar.
- Haptics: a light tap on a Force Touch trackpad when you Approve, Deny, Keep planning or answer a question.

## Token history

- **Today / 7 days:** total (26 pt rounded) and output, then a smooth hourly area chart (white line, white-to-clear gradient fill) labelled 00 06 12 18 now, or by weekday.
- **30 days:** a calendar heatmap, Monday first, 18 pt squares, brightness by usage (today outlined), next to "Busiest day", "Active days" and a Less/More legend.
- Then the top 5 projects as bars.

## Nib (mascot)

A small marshmallow monster: off-white squishy body lit from above, two short lavender horns with ridges (curving up and out; same-colored straight points read as cat ears), big dark eyes with catchlights, pink cheeks, and one fang. Drawn entirely in code (`UI/Mascot.swift`, a Canvas on a 60 fps TimelineView that only runs while visible).

| Mood | When | Behaviour |
|---|---|---|
| Idle | nothing running | Breathes, blinks every ~3.7 s, eyes follow your pointer. |
| Busy | agents working | Bobs, eyes scan side to side, wavy mouth. |
| Alert | something needs you | Hops every 1.6 s, round "o" mouth, coral "!" badge. |
| Happy | finished work you haven't seen | Eyes become ^ ^, open smile. |
| + Caffeinated | Amphetamine (or a caffeinate you ran) keeps the Mac awake | Holds a steaming brown mug, whatever the mood. |

Nib also dresses for the time, the weather and the day (`UI/Outfit.swift`), first match wins:

| When | Outfit |
|---|---|
| 22:00 to 06:00 | Striped pyjamas and a starry nightcap; z's drift up while idle. |
| 3 °C or colder, or snowing | Red beanie with a pompom and a scarf. |
| Raining | The day's outfit plus a yellow umbrella leaning on the left shoulder (behind the body, so hats sit in front), drops running off it. |
| Sunny and 24 °C or warmer | Sunglasses pushed up on the head. |
| Otherwise, by weekday | Mon bow tie, Tue flower on a horn, Wed beret, Thu necktie, Fri party hat, Sat sunglasses, Sun crown. |

Horns poke out through knitted hats. Clothes stay out of the eyes, the mouth and the alert badge's corner (top right), so every mood still reads; the canvas has 15% headroom so hats and hops aren't cut off. The still Nib in the closed notch leaves out z's and raindrops (frozen, they read as specks).

Nib sits in the panel header (34 pt) and fills the empty state (64 pt, "All quiet. Start a Claude session and I'll keep watch.").

## Menu bar

Icon (`UI/MenuIcon.swift`): Nib's marshmallow head (domed, wider at the bottom) with two small horns that bulge out and curl their tips back in, like an ox's, set apart from the head by a hairline gap. Straight triangles on top read as cat ears at 16 pt (ears never curl inward), and long horns sweeping out from the sides read as a devil; the big low eyes keep it cute. The face is punched out and follows the agents: round eyes and a smile when idle, eyes glancing right and a small flat mouth while working, wide eyes, an "o" mouth and a coral badge when something waits (the only non-template state, drawn in the menu bar's text color), ^ ^ when a session finished and you haven't opened it. A finished, unopened turn also adds a corner badge in the menu bar's own color to whatever face is showing (so you see it while others work); waiting's coral badge replaces it. The menu lists the counts and up to 8 sessions, then Show Notch, Sounds, Open at Login, and Quit.

## App icon

A graphite squircle (lighter at the top, like a lit display) with a black notch hanging from the top edge. Inside the notch: a dim grey "working" pip and the coral "needs you" light with a soft glow, plus a faint coral glow spilling below. Rendered by `scripts/make-icon.swift`.
