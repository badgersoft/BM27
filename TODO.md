# Band Manager 27: review TODO

Review of v0.12.0, December 2026. Every item below was checked against the
code. Where a soak or profile run backs it up, the evidence is given.
References are `file:line` from the v0.12.0 tree.

**Priority**

| Priority | Meaning |
| --- | --- |
| **P1** | Fix soon. The player can lose progress or get stuck, or the game misbehaves. |
| **P2** | Worth doing. Visible to players, or a real speed win. |
| **P3** | Tidy-up. Dead or duplicate code, stale comments. |

## How it was tested

| Run | What | Result |
| --- | --- | --- |
| Soak, 4 batches (`tests/soak_test.gd`) | 30 careers of up to 600 weeks, plus three 40-year careers (about 22,500 simulated weeks). Bot, lazy and chaos play styles, 11 of the 12 managers, all three difficulties, 20 home cities. Invariants are checked every week, with a save/load round trip every 50 weeks. | No crashes, no NaN or out-of-range stats, and no event queue, history or chart growing past its cap. **2 save/load mismatches** (see P1-2). |
| Profile (`tests/profile_week.gd`) | Weekly tick timed phase by phase at year 9, plus the UI's heavy calls. | See Performance. |
| PC, native | Full screenshot tour on a 1920×1080 screen (window fitted to 1324×993), plus the width probe. | No script errors. No page is wider than the screen, but the Band page has only 6 px to spare (1178 of 1184). |
| Phone, native (`--uiscale=2/3`, 2280×1052) | Screenshot tour plus the width probe. Monkey test: 4,000 random presses at XL. | L: no overflow. **XL: the Band page overflows** (1186 > 1104). Monkey: no script errors, 246 distinct buttons pressed. |
| Web (Chromium, `web_nothreads` export) | Screenshot tour at 1600×1200, and again with phone emulation (915×412, touch, DPR 2). Monkey test: 1,500 presses with phone emulation. | All 39 screens and modals render, with no script errors in either size, and the monkey found none. **Missing ★ and ♥ glyphs** (P1-8). The simulation runs at about the same speed as native: 142 bot weeks took 12.4 s in the browser against 10.2 s native. |

---

## P1: bugs to fix first

**All eight are fixed in v0.12.2.** `tests/p1_test.tscn` checks each one (see
Testing in the README). The original notes are kept below for the record.

Tested after the fixes:
- **`tests/p1_test`:** every check passes. Every saved key comes back
  byte-identical, and the save is about 150 KB at year 3, taking about 10 ms.
- **Soak:** 12 more careers of up to 600 weeks (about 7,000 weeks, one batch
  with weekly autosaves) found no save/load mismatch and no issues.
- **Native:** the PC and phone XL tours and 2,500-press monkeys found no
  script errors.
- **Web:** the phone tour showed ★ and ♥ on the genre buttons and gig stars.
  The monkey found no script errors, the save and its `.bak` reached
  IndexedDB, and a save written in the browser loads in the native build.

### P1-1 · The event on screen is lost when the game saves or closes
**Fixed in v0.12.2:** `Game.current_event` holds the event on screen, and
`save_game()` writes it back at the front of the queue. It is cleared when the
event is resolved or its screen closes, so a resolved event can't come back.

**Where:** `game.gd:816` `pop_event()`, `hq_screen.gd:277`, `main.gd:53-62`.

`pop_event()` takes the event out of `queue` before its modal opens. The
autosave on `APPLICATION_PAUSED/FOCUS_OUT`, and the save on window close,
then write a queue without it.
- **On a phone:** switching apps while the modal is open and having the OS
  kill the game loses the choice:
  - name_release loses the producer fee and demos, and no single comes out;
  - an album keeps the label advance and uses up 10 demos, but the album
    never arrives;
  - a lost split ("end") modal means the band carries on.
- **Anywhere:** players can dodge a bad random event by quitting.

**Fix:** look at the front event without removing it (`queue[0]`), and
remove it in `resolve_event()`. Or keep a `current_event` and save it.

### P1-2 · Saves lose float precision (the soak's save/load mismatch)
**Fixed in v0.12.2:** saves are now `user://bm27_save.dat`, written with
`open_compressed(ZSTD)` + `store_var` and read back exactly. An old
`bm27_save.json` still loads, and the next save replaces it.

**Where:** `game.gd:901` `JSON.stringify(d)`.

Godot's JSON writer keeps 15 significant digits, and its parser is not
exactly rounded either. On a year-4 save, **452 of 800 musician stats and 83
of 95 chart powers come back slightly different**, and so does `funds`.

This is what the soak's two "members" mismatches were: a stat sitting on a
rounding edge flips after a load. It is tiny, but:
- it breaks determinism, which the tests and any future "replay a seed" mode
  rely on;
- it could flip a threshold check after a load, such as when a member
  complains.

`JSON.stringify(d, "", false, true)` (full precision) still changes 38 of 800.

**Fix:** save with `FileAccess.open_compressed(path, WRITE, COMPRESSION_ZSTD)`
plus `store_var(d)`. Keep the JSON reader for existing v5 saves.

| Format | Size | Encode | Decode | Values changed |
| --- | --- | --- | --- | --- |
| JSON now | 386 KB | 13 ms | 12.6 ms | 452 / 800 |
| `var_to_bytes` + zstd | **151 KB** | **4.4 ms** | 7.6 ms | **0** |

The binary format is also exact for ints, so the int clean-up loop in
`load_game()` (`game.gd:926-944`) is only needed for old JSON saves.

### P1-3 · A save that is cut short loses the career
**Fixed in v0.12.2:** the save goes to `.tmp` first, the previous save is kept
as `.bak`, and a save that fails to load falls back to the `.bak`.

**Where:** `game.gd:899-901`.

The save is written straight over `bm27_save.json`. If a phone kills the app,
the battery dies, or a browser tab closes mid-write, the file is truncated,
`load_game()` fails, and the career is gone.

**Fix:** write to `bm27_save.tmp`, then
`DirAccess.rename_absolute(tmp, path)`. Keep the previous file as `.bak`,
and load the `.bak` if the main file fails to parse.

### P1-4 · A single that drops out and climbs back is marked "gone" anyway
**Fixed in v0.12.2:** an `out` or `gone` release that is back in the top 30
national, top 10 local or top 20 album chart is `charting` again and earns again.

**Where:** `charts.gd:332-337`.

`out → gone` happens the following week without checking whether the song is
back in a chart. The entry stays in the chart pool, so the song keeps
charting but **earns nothing and is no longer tracked**. This hits exactly the
slow-burning "A Little Out There" feels and sleeper hits that were designed
to re-enter.

**Fix:** in the `out` branch, if `nat > 0 or loc > 0`, set
`status = "charting"`.

### P1-5 · Begging the band to stay is free when you can't pay
**Fixed in v0.12.2:** the plea only gets its 50% roll if the peace offering is
paid. When you can't afford it, the button is disabled and says so.

**Where:** `events.gd:722`, button at `event_view.gd:616`.

`Game.spend()` fails (and shows a toast), but the 50% "crisis averted" roll
happens anyway.

**Fix:** if `spend` fails, return a "can't afford it" result, or disable the
button when `funds < cost`.

### P1-6 · Toasts block clicks for 2.4–6 seconds
**Fixed in v0.12.2:** as suggested.

**Where:** `main.gd:189-195`.

The toast panel is set to `MOUSE_FILTER_IGNORE`, but the `UI.hbox` inside it
keeps the container default (`PASS`). Taps under a toast are swallowed. Toasts sit at
the bottom centre, so they can cover page content and the lower buttons of
modals, such as the release-name modal when its "already taken" toast shows.

**Fix:** set `h.mouse_filter = Control.MOUSE_FILTER_IGNORE`.

### P1-7 · NEXT WEEK can lock up for the rest of the session
**Fixed in v0.12.2:** as suggested. `_on_next()` restarts a stuck event chain
when no modal is open.

**Where:** `hq_screen.gd:261-277`.

`_processing` is cleared only when the event chain finishes. If any event
presenter hits a script error before it calls `done`, every later NEXT WEEK
goes to `process_events()`, which returns at once.
- One possible trigger: `event_view.gd:353` indexes `Game.musicians[id]`
  without `has()`.

**Fix:** in `_on_next()`, reset `_processing` when `not main.has_modal()`.
This also puts the unused `has_modal()` to work.

### P1-8 · Web: ★ and ♥ show as empty boxes
**Fixed in v0.12.2:** `assets/fonts/BM27Symbols.ttf` (12 KB, ★ ☆ ♥ ♡ ♪ from
DejaVu Sans) is a fallback on every theme font. Checked on the web build.

**Where:**
- `home_page.gd:196` and `end_screen.gd:44`: the ★ after founder members;
- `band_page.gd:58`: "★ founder";
- `util.gd:164`: `stars_text()`, used in the weekly report's "crowd rating" line;
- `band_name_screen.gd:90`: the ♥ fan count on every genre button.

None of the five bundled fonts (Barlow, Barlow Condensed, Bebas Neue,
Playfair) contains U+2605 ★ or U+2665 ♥; I checked with `FontFile.has_char`.
Native builds can quietly borrow the glyph from a system font, but **a
browser build has no system fonts**. The web tour shows "Rock ▯1" on every
genre button and "Marcus Cooper ▯" on Home. Every other non-ASCII character
in the scripts (£ · — – − × ± ½ é ö ° © • “ ”) is in the fonts.

**Fix:** use the existing `star` and `heart` icons (`Icons.make`) next to the
label, or add a tiny symbols font (just ★ ♥ ☆, a few KB) as a fallback on
the theme fonts. Then re-check with `--autotest` on the web build.

---

## P2: visible bugs and worthwhile improvements

### Game logic
- **Interview result shows "Listeners ±0" when it backfires.**
  `events.gd:440` measures `before` after `public.lose()` and `deepen()`
  have already run in the `match`. Move `var before := Game.listeners` above
  the `match`.
- **Gig estimate ignores the Final Tour.** `game.gd:767`: the walk-in part of
  `estimate_attendance` lacks the `×1.5` for tours that `play_gig` applies
  (`week_sim.gd:497`), so on tour the estimate on each offer card is too low.
  This is also duplicate code (see P3).
- **A gig can be booked against your home crowd, then placed in a city that
  barely knows you.** `generate_gig_offers()` (`week_sim.gd:430-447`) checks
  eligibility with `expected_crowd(i, base_city)`, but then places each offer
  with `_offer_city()` (`:410`), which can pick any city you reach. Check
  eligibility in the city the offer is placed in.
- **Famous bands get "No venues are willing to book you".** `week_sim.gd:454`:
  a flat 6% chance each month wipes all offers, whatever your fame. The PC
  tour hit it with a Household Name band (fame 70, 385k listeners, a 5★
  last gig). Limit it to fame < 25, or give a reason ("every venue in town is
  booked for festival season").
- **Random and fame events can hit someone who has left the band.**
  `events.gd:634`: `Game.musicians.get(ev.mid)` doesn't check
  `status == "band"`. An earlier "release" answer in the same queue means
  `happy_member`, `downgrade` and `member_fame` land on the ex-member, with
  their portrait shown.
- **One week you can't afford Promote switches your focus for good.**
  `week_sim.gd:164` sets `Game.focus = "rehearse"`. The band does rehearse that
  week, as the report says, but Rehearse stays selected for every week after,
  with nothing to tell the player. Use a local override for that week only.
- **Legacy score still assumes a Top 40.** `game.gd:847` uses
  `(41 - best_nat) * 60`. Use `Charts.NAT_SIZE + 1 - best_nat`.
- **"The band's 3th statement".** `media_data.gd:106` hard-codes "th".
  `events.gd:224` fills in 3–40, and `U.ordinal()` (`util.gd:144`) exists but
  is never called.
- **`fans_flat` ignores its value.** `events.gd:664` always takes 2%; use the
  number.
- **Missing flags load with the wrong defaults.** `game.gd:942-944`: a missing
  `final_tour_start` becomes `0`, which `is_final_tour()` reads as "on tour".
  The `last_*_week` keys should default to `-99`. Every current save has the
  keys, so this is latent, but it will bite the first time a flag is added.
  Use per-key defaults.
- **Saved events point at data tables by list position.** Queued events store
  indices: the `RANDOM_EVENTS` idx, outlet idx, producer and label idx, venue
  idx. Inserting one new event or outlet in an update sends old saves to the
  wrong event, or out of range. Store ids. Interview reach also depends on
  outlet order (`events.gd:403`, `<= 5`, `== 6`); give each outlet a `scope`
  field.
- **Runs can't be reproduced.** `events.gd:144-145` uses its own
  `RandomNumberGenerator` with `randomize()`, so a seeded career still
  differs run to run. This made the soak mismatch hard to chase. Use the
  global RNG (or one shared helper, see P3).

### Long careers (seen in the 40-year soaks)
- **No new musicians ever appear.** The 200-player pool is built once at new
  game (`data.gd:126-150`). In a 40-year career every musician in the market
  is 40 years older. The "always one free hopeful" promise (`game.gd:532`)
  relies on low-skill free agents, but they keep training and ex-members hold
  grudges for ever, so it wears away over time (not measured). Add a yearly intake of young hopefuls and retire the oldest;
  see the gameplay list.
- **Local rivals all end up at fame 45.** They start at fame 2–28
  (`game.gd:126`), and `week_sim.gd:590-597` adds `+0.03` a week (about +1.6
  a year) on top of a random walk, with a cap of 45. Within 10–30 years every
  one of them hits the cap, and the local scene becomes a flat wall of 45s. Let them fall as well as rise, or retire
  and replace them.
- **One big peak means a permanent slump.** `peak_reach` only ever goes up
  (`week_sim.gd:616`), and the slump (`:316`) and collapse (`:630`) checks
  compare against it. Let it decay slowly, say 1% a month.
- **Money stops mattering.** Bot careers reach £1bn by year 12 and £5bn by
  year 40, so late-game choices have no cost. See the gameplay list for money
  sinks.
- **The record books grow for ever.** `charts.gd:207-221` keeps every No.1
  (about 950 singles and 740 albums after 40 years), and `titles_in_use()`
  walks all of them. The page shows 10. Keep the top 50 per kind.
- **Difficulty belongs to the settings, not the save.** It can be switched
  mid-career and isn't recorded in the Hall of Fame (`settings.gd:10`). Store
  it in the save and show it on Hall of Fame entries.

### Performance
Year-9 profile, per week. This ran on a shared 4-core test machine, so
compare the numbers with each other rather than reading them as absolute:

| Phase | ms/week | Note |
| --- | --- | --- |
| Public.step (organic fans) | ~43 | Loops all 29k people. Skip people with `f == 0`; use cumulative weights in `_pick_city` (`public.gd:644`). |
| Charts weekly update | ~43 | `titles_in_use()` (`charts.gd:72`) is rebuilt for **every** new rival entry (about 8 a week, 138 at new game), and walks every chart record. Build it once per update and add titles as they're used. |
| Gig offers (month start) | ~25 avg, ~100 peak | Up to 8 full `gig_crowd()` passes over every engaged person. |
| Autosave | 28–80 | Also runs after **every** event resolved, and on every focus-out (see below). |

Calls made by the UI:
- **`estimate_attendance()` takes about 9 ms per call.** `public.gig_crowd()`
  loops all engaged people, with a linear `pc in area` search
  (`public.gd:790-805`). The Gigs page calls it once per offer card
  (`gigs_page.gd:57`), and Home calls it on every refresh with a gig booked
  (`home_page.gd:94`). Keep per-city, per-tier totals in `_recount()`, or
  cache per (venue, week).
- **`top_fans(25)` takes about 43 ms on every Fans page refresh.** It sorts
  every fan (`public.gd:896`), and its epsilon comparator is not transitive.
  Use a partial selection that keeps the best 25.
- **The whole HQ is rebuilt 3+N times per week.** `hq_screen.gd:87-101`:
  - `refresh()` rebuilds the top bar, the nav and the page;
  - direct `refresh()` calls don't cancel the deferred one from
    `_mark_dirty`;
  - NEXT WEEK triggers one rebuild from `advance_week`, one from
    `open_page`, one per event, and one at the end;
  - signing on the Talent page and the HIRE buttons rebuild twice.

  Send every refresh through the dirty flag, and rebuild only the page when
  you switch tabs.
- **Save less often.** Today the game saves after every `resolve_event`
  (`game.gd:828`), after every week (`:808`), and on every focus-out
  (`main.gd:59-62`). On web, focus-out means every canvas blur and tab switch.
  - Save once when the event queue empties.
  - On focus-out, save only if something has changed since the last save.
- **Gig-night art is re-rasterised every time it opens.** `stage_art.gd:55-78`
  builds a 1500×570 SVG of about 1000 elements each time the gig modal opens.
  Cache the texture per venue and seed. This is most noticeable on
  single-threaded web.
- **`market()` repeats work.** `game.gd:503-530` calls `has_perk("scout")`
  (a linear search) inside the loop over 200 musicians, and calls
  `value_of()` (which uses `pow`) inside the sort comparator. Hoist both.
- **Small per-draw costs:**
  - `meter.gd:20-35` creates new StyleBoxFlats on every `_draw`;
  - `stage_art.gd:397` sets `custom_minimum_size` inside `_draw`.

### Web & mobile
- **The Band page overflows on phone XL.** The probe measured 1186 px of
  minimum width against 1104 px available. The member-card tag row
  (`band_page.gd:53-56`: age, genres, temperament) is an HBox that never
  wraps. Use an `HFlowContainer`, as `musician_view.gd:97` already does. PC
  has only 6 px to spare, so a longer genre pair would overflow there too.
  Other rows that look likely to overflow on narrow screens (estimated from
  font sizes, not measured):
  - `releases_page.gd:45-53`: chip row;
  - `scene_page.gd:44`: fixed 230 px name;
  - `gigs_page.gd:99`: unclipped venue names in a 6-column grid;
  - `end_screen.gd:15`;
  - `fans_page.gd:90`.
- **A file removed during a web save sync makes that sync fail.** The web
  monkey logged one `Failed to save IDB file system: undefined`, just after it
  started a new career (`delete_save()`). Godot syncs `user://` to IndexedDB
  in the background, and Emscripten's IDBFS fails a sync if a file it listed
  is deleted before it is copied. The next sync catches up, and the save
  written after the error loaded fine. The only risk is closing the tab in
  that moment. Low priority.
- **Phone browsers get the desktop UI.** `OS.has_feature("mobile")` is false
  on web, so a phone browser gets scale M and focus rings on tap
  (`settings.gd:55`, `ui.gd:44`). Also check `web_android`, `web_ios` or
  `DisplayServer.is_touchscreen_available()`.
- **You can't type on a phone browser.**
  `export_presets.cfg:249 html/experimental_virtual_keyboard=false`, so the
  custom band name (`band_name_screen.gd:173`) and custom song title
  (`event_view.gd:465`) can't be typed. Turn it on.
- **Some information is only in tooltips, which don't exist on touch screens:**
  - genre blurbs and the meaning of the manager's ★ on the band-name screen
    (`band_name_screen.gd:85-91`), at a key decision;
  - the "+N contentment" of each gift and bonus (`band_page.gd:164, 173`);
  - fan details, region city lists and the demo bar
    (`fans_page.gd:110, 256`, `home_page.gd:292`).

  Show the selected genre's blurb under the grid, and add the contentment
  value to the button text.
- **Three tooltips never show at all** because their control ignores the
  mouse:
  - `charts_page.gd:79-82` (a `UI.label`);
  - `fans_page.gd:269` (Meter forces IGNORE);
  - `city_select.gd:61-62` (a label inside a Button).
- **On short screens the NEXT WEEK block covers a lot of the page.** It is
  250×66 plus the month pill, and on a phone it hides MANAGE BAND and part of
  the stats. Pages do have 110 px of bottom padding, so content can scroll
  clear, but on phones a docked bottom bar would hide less.
- **Portrait phones in a browser** get the UI at about 0.3×, because the
  1280×720 base layout is fitted to a 412 px wide screen. Native builds lock
  landscape; web can't. Show a "rotate your phone" overlay when
  height > width.
- **The layout is fixed when a page is built.** Column counts, the narrow
  top bar and modal widths are read from the viewport size at build time,
  and nothing listens to `size_changed`. Resizing a browser window keeps the
  old layout until the next refresh. Connect
  `get_viewport().size_changed` to `refresh`.
- **Download size.** The wasm is 39.5 MB raw (10.1 MB gzipped); the pck is
  1.15 MB. Make sure the host serves `.wasm` compressed (itch.io does). A
  custom web template built with an engine build profile (2D only, no 3D,
  physics or navigation) would make it a lot smaller.
- **Closing a browser tab doesn't run the close-time save.** Web gets no
  `WM_CLOSE_REQUEST`, so it relies on the focus-out autosave, and nothing is
  saved when autosave is off. Always save on focus-out on web (after the
  "something changed" check above).

### Other UI bugs
- **A dismissable modal closes on any mouse button.** `main.gd:105-107`: the
  wheel or a right-click on the dim closes pause, confirm, offer, upgrade and
  genre dialogs. Check `button_index == MOUSE_BUTTON_LEFT`, as
  `recruit_screen.gd:93` does.
- **Modals are closed by `null`.** About 20 modals do
  `var m; ...; m = open_modal()`, and their buttons call `close_modal(m)`.
  - A double tap in one frame, or a callback that opens a modal before
    closing its own, closes the wrong one.
  - In `EventView._choose` that can resolve an event twice.

  Disable the choice buttons on the first press.
- **Window minimum size off-centres the window.** `main.gd:47`: the minimum
  size (960×540) is applied after `_fit_window()` centres the window, so on a
  1366×768 screen the window jumps to 960 wide off-centre. Set `min_size`
  before fitting.
- **Labels are measured before they're in the tree.**
  `band_page.gd:81, 87` and `event_view.gd:448` call `get_line_height()`
  then, so they measure with the default font. Setting the theme as the
  project theme (`gui/theme/custom`) fixes all of them.
- **Empty states:**
  - the Fans table header shows above "no fans yet" (`fans_page.gd:89-102`);
  - "Nothing yet." in the Inbox is followed by an empty card
    (`inbox_page.gd:7-9`).

---

## P3: dead code, duplicates and clean-up

### Code that can be deleted
All checked with grep over `scripts/` and `tests/`.

**Functions and fields nothing uses:**

| What | Where |
| --- | --- |
| `WeekSim.is_big()` | `week_sim.gd:387` |
| `Events._has()` | `events.gd:13` |
| Icons `starFill`, `up`, `down`, `plus` | `icons.gd:18, 36, 37, 41` |
| `UITheme.F_COND` **and the font file** `BarlowCondensed-SemiBold.ttf` (109 KB, ships in every export) | `ui_theme.gd:30` |
| Unused parameters: `UI.rich(size)`, `UI.hbox(children)`, `UI.spacer(min_size)` | `ui.gd:20, 51, 100` |
| Unused parameters: `roll_weekly(_rep)`, `_hall(rng)`, `_crowd(c)` | `events.gd:19`, `stage_art.gd:101, 315` |
| Fields never set from outside: `stage_backdrop.crowd`, `.seed_val`, `meter.track` | `stage_backdrop.gd:7-8`, `meter.gd:11` |
| `ManagerData` `gender`, on all 12 managers and never read | `manager_data.gd` |
| `apply_gig()`'s return value, `release_now()`'s return value | `public.gd`, `events.gd` |
| `_apply_news_effect()`, a one-line wrapper around `shift_public()` | `events.gd:369` |

**Branches that can never run:**
- The `real < 0` branch in `Public.add_listeners()` (`public.gd:660-662`): no caller passes a negative value.
- `if fame >= 25.0` at `week_sim.gd:240`: always true there, because `fame < 25` with a negative review has already returned at `:236`.
- The `gigs[0].name` fallback in `Data.local_venue_name()` (`data.gd:77`).

**Old-save paths, unreachable since `SAVE_VERSION` 5** (`load_game()` rejects
anything older):
- the `shape < 0` path in `Charts.curve()` (`charts.gd:29-34`);
- the `get("shape")`, `get("wk1")`, `get("feel")`, `get("sleeper")`,
  `get("genre2")` and `get("fame")` fallbacks;
- the `last_fame_event` and `fame` fix-ups in `game.gd:933-934`.

**Data that is written but never read.** Show these on the end screen or drop
them:
- `stats.best_rating`, `stats.hired`, `stats.spent`, `stats.best_album`;
- `flags.final_tour_gigs`;
- the event key `producer_day` (`events.gd:516`).

**Lines that repeat earlier work or do nothing:**
- `member_quits` sets `grudge` again (`game.gd:627`).
- `_release` sets a `cooldown` that a permanent grudge makes pointless.
- The `form_band` loop at `game.gd:227-231` repeats `sign_musician`.
- `_title_options` copies `used` into `taken` (`data.gd:387`).
- `Data.genre()` calls `_ready()` by hand (`data.gd:24`).
- `home_page.gd:92` has `weeks_left + 0`.
- `event_view.gd:252-253` sets autowrap again.

**Stale comments** to update:
- `charts.gd:124, 193`
- `public.gd:156, 440, 819` (`real_fans` returns the simulated count)
- `week_sim.gd:221` (empty section header)
- `util.gd:57` (the money example sits on `version()`)
- `name_data.gd:4` (`{V}` has no pool)
- `media_data.gd:121` (`{venue}` and `{single}` are never used)

**Tests and dev code:**
- `tests/perf_check.gd:18` passes `true` for the `travel: float` parameter
  (changed in 202912f).
- `tests/out_portraits.png.import` is tracked, but its PNG is gitignored.
- `tests/sim_test.gd:63` and `autotest.gd:57` overwrite or delete the real
  `user://` save. Point them at a test save path.
- `scripts/autotest.gd` and `scripts/dev/auto_player.gd` ship in release
  builds, because the export filter only excludes `tests/*`.
  - `main.gd:49` always calls `AutoTest.maybe_run()`.
  - `--probe` loads `tests/width_probe.gd`, which exports don't contain.
  - Gate on `OS.is_debug_build()` and add `scripts/dev/*` to the filter, or
    move both into `tests/`.

**Dummy and placeholder code:** none. There are no TODO, FIXME or dummy
markers anywhere, and no art is unused except the font above. The OFL
`.txt` files must stay, because the font licence requires them.

### Duplicate code to merge
**Weighted random pick, written 5 times:**
- `Public._weighted` (`public.gd:255`)
- `Public._pick_city` (`:644`)
- `WeekSim._offer_city` (`week_sim.gd:410-423`)
- `Charts._pick_artist` (`charts.gd:58-66`)
- the private RNG in `events.gd:144`

Replace them with one `U.weighted_index(weights, rng = null)`, which also
fixes the reproducibility item.

**Game logic:**
- **Happiness clamp, 20 copies.** `m.happy = clampf(float(m.happy) + d, 0, 100)`
  appears 9 times in game.gd, 9 in events.gd and twice in week_sim.gd. Add
  `Game.add_happy(m, d)`.
- **Crowd estimate, written 3 times.** `expected_crowd()` (`game.gd:306`),
  `estimate_attendance()` (`game.gd:761`) and `play_gig()`'s walk-in maths
  (`week_sim.gd:496-512`). The copy has already drifted (the Final Tour bug
  above). Make one function that returns the crowd breakdown, and use it in
  all three.
- **Real-people conversion, written twice:** `week_sim.gd:537` and
  `game.gd:705`.
- **Producer and label share the same studio flow:** the "it" roll, the 5%
  big hit, the crate perk and the name_release queue
  (`events.gd:506-516` and `527-540`). Extract `_studio_release()`.
- **The UI recomputes money the resolver also computes**, so the two can show
  different numbers:

  | Amount | Resolver | UI |
  | --- | --- | --- |
  | `cash_scale` | `events.gd:648` | `event_view.gd:591` |
  | Interview fee | `events.gd:445` | `event_view.gd:284` |
  | Documentary and film fees | `events.gd:700` | `event_view.gd:602` |
  | Label advance | `events.gd:524` | `event_view.gd:515` |

  Add `Events.fee_of(ev)` and `random_cash()` helpers next to `random_cost()`.
- **Week sim changes `funds` directly** at `week_sim.gd:80-81, 90, 166-167`,
  bypassing `Game.spend()`. The eviction path also skips `stats.spent`.
- **Smaller copies:**
  - the documentary and film branches (`events.gd:702-712`);
  - `roundf(x / step) * step`, 11 times (add `U.round_to`);
  - `Game.ROLES` is the same as `InstrumentData.ROLES`;
  - the `lineup` dict literal is written twice (`game.gd:27, 88`).

**UI:**
- **Segmented tab bar, 5 times:** `talent_page.gd:148`, `recruit_screen.gd:50`,
  `charts_page.gd:9`, `releases_page.gd:22`, `settings_screen.gd:78`. Add
  `UI.segmented(options, selected, callback)`.
- **Musician tag row:** `band_page.gd:53-56` and `musician_view.gd:97-102`.
  Make it one `MusicianView.tags(m)` built on HFlow, which also fixes the
  phone overflow.
- **"Open Talent on this role", 3 times:** `home_page.gd:186`,
  `band_page.gd:29`, `hq_screen.gd:106`. Add `hq.open_talent(role)`.
- **Setup-screen top row (BACK, spacer, steps), 5 times.** Four screens
  preload `manager_select.gd` just to call `_steps`. Move it to `Screen`.
- **Also repeated:**
  - fixed N-line labels: `band_page.gd:80, 86`, `event_view.gd:447`;
  - clipped labels, 8 times;
  - priced-option rows in modals: `band_page.gd:127-211` and
    `event_view.gd:355-400`;
  - hand-built scroll containers that `UI.scroller` already covers:
    `hq_screen.gd:44`, `main.gd:115`;
  - `hq_screen._stat`, which rebuilds `UI.stat`.
- **`event_view.gd:5` preloads BandPage** just for the static
  `treat_options()`. Move that helper to `MusicianView`.
- **Static page state carries over to a new career:** `TalentPage.role`,
  `ChartsPage.tab` and `ReleasesPage.tab`.

---

## Test tools added in this review
- **`tests/soak_test.tscn`** plays many full careers, checking invariants
  weekly and round-tripping the save every 50 weeks.
  ```
  godot --headless --path . res://tests/soak_test.tscn -- --careers=12 --weeks=600 --seed=1 --style=mixed
  ```
  `--style` is `bot`, `lazy`, `chaos` or `mixed`. Add `--autosave` to keep
  weekly autosaves on.
- **`tests/profile_week.tscn`** times each phase of the weekly tick, plus the
  heavy UI calls, in a late career.
  ```
  godot --headless --path . res://tests/profile_week.tscn -- --warmup=400 --weeks=100
  ```

Run parallel copies with separate `XDG_DATA_HOME` directories so they don't
share one `user://` save.
