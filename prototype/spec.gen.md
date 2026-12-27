# BQN data viewer TUI

Reads a recording of a BQN run; shows its call tree, source and values.
Not in scope: recording or running BQN, live reload, editing, mouse.

## Stack
- Go standard library + `golang.org/x/term` (raw mode, size), own `go.mod` in `prototype/`. No TUI framework. Run: `go run . <recording>`
- Pure core: `Update(State, Event) State`, `Render(State, width, height) string`
- Shell: alternate screen, raw mode, full redraw per key or `SIGWINCH`, plain ANSI codes. A lone `ESC` byte is Esc; ignore longer escape sequences.

## Recording (provisional)
One `•Repr`'d BQN list per line, in execution order; `•BQN` reads each back. Example program, then its recording (`…` marks cuts):

```bqn
Sq←{𝕩×𝕩}
Tab←{t←𝕩×⌜𝕩⋄•Show t⋄Sq t}
Tab 1+↕4
```
```bqn
⟨"meta",1,"tab.bqn","Sq←{𝕩×𝕩}…"⟩             # version, path, source; always first
⟨"call",1,0,"Tab",13‿34,⟨⟩,(<1‿2‿3‿4)⟩       # id, parent (0: top level), name, span, 𝕨, 𝕩
⟨"set",1,"t",14‿20,(<(4‿4⥊1‿2‿3‿4‿2…))⟩      # parent, name, span, value
⟨"out","┌─ …"⟩                               # printed text
⟨"call",2,1,"Sq",3‿8,⟨⟩,(<(4‿4⥊1‿2…))⟩
⟨"ret",2,(<(4‿4⥊1‿4‿9…))⟩                    # id, result; or ⟨"err",id,message⟩
⟨"ret",1,(<(4‿4⥊1‿4‿9…))⟩
```
- Value: `<v` is data, a string is display text, `⟨⟩` is absent (`𝕨` of a monadic call).
- Use text (`•Fmt v`) if `v` contains a function, modifier, namespace or NaN: `•Repr` or `•BQN` fails on some of these.
- `•Repr` leaves newlines raw inside strings: write them as `@+30`, and swap back before reading.
- Span: `start‿end`, end exclusive, in code points of the source. Name: `""` if anonymous.
- `•Repr` writes `""` as `⟨⟩`, so treat them as equal.
- Go parses only what `•Repr` emits: numbers (`¯ . e ∞`), `'c'`, `@`, `"s"` (`""` escapes `"`), `a‿b`, `⟨a,b⟩`, `(<v)`, `(shape⥊list)`. It keeps each value's literal text for display.

## Main screen
At 60x16, the minimum size:
```
┌ tab.un ───────────────────────────────────────────── 2/3 ┐
│  Tab 1‿2‿3‿4 → [4‿4] │ Tab←{t←𝕩×⌜𝕩⋄•Show t⋄Sq t}         │
│> ├─t ← [4‿4]         │      ^^^^^^                       │
│  └─Sq [4‿4] → [4‿4]  │ ← Define                          │
│                      │ × Sign / Multiply                 │
│                      │ ⌜ Table                           │
│                      │                                   │
│                      │ t  4‿4 num  1…16  view: text      │
│                      │ 1 2  3  4                         │
│                      │ 2 4  6  8                         │
│                      │ 3 6  9 12                         │
│                      │ 4 8 12 16                         │
│                      │                                   │
│                      │                                   │
└──────────────────────┴───────────────────────────────────┘
 / filter  j/k move  v view  Tab logs  q quit
```
- Left: 3/8 of the width. One row per `call` (`𝕨 name 𝕩 → result`) or `set` (`name ← value`).
- Row values: literal or display text if one line of ≤12 characters, else `[shape]` for data and `[text]` for text. Anonymous name: block source, cut to 12.
- Failed call: `→ !`. Unfinished: `→ …`.
- Right, for the cursor row: first source line of the span, underlined with `^`; names of its distinct primitives and `← ↩ ⇐` (built-in table); then `𝕨`, `𝕩` and result or error, or the assigned value.
- Cursor row in reverse video, always visible. Cut overflow with `…`, never wrap.

## Views
| View       | Draws                                                                | For                                      |
| ---------- | -------------------------------------------------------------------- | ---------------------------------------- |
| `text`     | Rank 2 without nesting: right-aligned grid. Else the literal or text | Everything; fallback for the others      |
| `shade`    | `" ░▒▓█"` at `⌊0.5+4×(x-min)÷max-min`; `▒` if all equal               | Finite numbers, rank 1–2                   |
| `distinct` | `█` coloured per distinct value, plus legend; `a`–`h` if `NO_COLOR`  | Numbers/characters, rank 1–2, ≤8 distinct      |

## Logs screen
Full-width list of `out` lines, same frame and cursor.

## Keys
| Mode   | Key       | Effect                                                 |
| ------ | --------- | ------------------------------------------------------ |
| Normal | j / k     | Move cursor, stop at the ends                          |
| Normal | /         | Filter mode, keeping any current filter                |
| Normal | v         | Next view                                              |
| Normal | q         | Quit                                                   |
| Normal | Tab       | Logs mode                                              |
| Logs   | j / k     | Move cursor, stop at the ends                          |
| Logs   | Tab       | Normal mode                                            |
| Filter | text      | Add to the filter, move cursor to first match          |
| Filter | Backspace | Delete last character                                  |
| Filter | Enter     | Keep filter, Normal mode                               |
| Filter | Esc       | Clear filter, Normal mode, cursor stays on the same row |
| Any    | ^C        | Quit                                                   |

Filter: case-insensitive substring of the row text. Shows matching rows only, without tree lines.

## Edge cases
- Empty tree, filter result or logs: centred "Nothing recorded", "No matching rows", "No output".
- Below 60x16: only "Terminal too small".
- Bad file or stdout not a terminal: message on stderr, exit 1. Ignore an incomplete last line.
- Always restore the terminal, even on a crash.

## Milestones
Each ends with passing `go test ./...`.
1. `testdata/tab.un` from the example; `Render` matches the mockup exactly, ignoring style and trailing spaces.
2. Navigation, Logs, terminal loop. Cursors survive mode switches and resizes.
3. Filter. `sq` shows only the `Sq` row; `q` and `j` type into the filter.
4. Views. `t` in `shade` is `  ░░`, ` ░░▒`, `░░▒▓`, `░▒▓█`.
5. Edge cases.

## Open questions (assumed answer)
- Logs means printed output? (yes)
- `q` quits from Logs? (no)
- Can the recorder supply names? (not always)
