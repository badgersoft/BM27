# Band Manager 27

*A rock band management simulation by **Badger-soft**.*

From Nan's garden shed to Wombley Stadium. Pick a manager, scrape together four
musicians, book grotty gigs, survive the egos, climb the charts, and either
retire as legends on a Final Tour or watch it all fall apart.

Built with **Godot 4.7** (2D, GL Compatibility renderer) for **PC and mobile**.

---

## Running it

1. Install [Godot 4.7](https://godotengine.org/download) (standard build, no .NET needed).
2. Open Godot → **Import** → select this folder's `project.godot`.
3. Press **F5** (Run Project).

The game is landscape-only. On desktop the window opens at 1600x1200 (4:3), or smaller if the
screen can't fit that. The UI scales with the window (`canvas_items` stretch,
`expand` aspect), so it works from 16:9 monitors to 20:9 phones and 4:3 tablets.
There's also an Interface Size setting (S/M/L/XL); phones default to L.

## Exporting

`export_presets.cfg` contains presets for **Windows, macOS, Linux, Android, iOS and Web**.
Install the export templates first (*Editor → Manage Export Templates*), then use
*Project → Export*. Builds go to `builds/` (git-ignored).

| Platform | What you still need to supply |
|---|---|
| Windows / Linux | Nothing. |
| macOS | Signing/notarisation if you want to distribute outside your own machine. |
| Android | A keystore (*Editor Settings → Export → Android*) and the Android SDK. Package: `com.badgersoft.bandmanager27`, arm64. |
| iOS | Your Apple Team ID in the iOS preset, then build the exported Xcode project. |
| Web | Nothing (single-threaded build, so no special server headers needed). |

Saves live in `user://` (`bm27_save.dat`, `bm27_halloffame.json`, `settings.cfg`). The career
save is binary and zstd-compressed, written to a `.tmp` file first, and the previous save is kept
as `bm27_save.dat.bak` in case the new one is damaged. An old `bm27_save.json` still loads.
The game autosaves once each week's events are dealt with, and, if anything has changed, when
a phone sends the app to the background or a browser tab loses focus (on the web even with
autosave off, as a closing tab gets no other chance to save).

---

## How it plays

| Brief item | Where it lives |
|---|---|
| Main menu: Information, Settings, *Let's Get Famous* | `scripts/screens/main_menu.gd` (+ Continue, Hall of Fame) |
| 4 managers offered from 12 (4 female, 8 male, data-driven) | `scripts/data/manager_data.gd`. Add/remove freely, nothing depends on the count. |
| Cartoon portraits | `scripts/ui/portrait.gd`: vector SVG faces built from a "look" (hair, beard, glasses, clothes, age lines...), rasterised at runtime so they're crisp at any resolution |
| Bio, tastes, favourite genre, spoof favourite album, £500–£5,000 funds | Manager data |
| 12 rehearsal spaces (Nan's Shed → The Townhouse, London) | `scripts/data/venue_data.gd` (`PRACTICE`) |
| 15 gig venues, Village Hall (25 people, £100, £2.50 a head + half the bar) → Wombley (100,000, £100 a head + merch) | `scripts/data/venue_data.gd` (`GIGS`) |
| 50 musicians per role, freelancers to superstars, skill + potential | `scripts/autoload/data.gd` builds a fixed seeded database. Stars/Superstars are spoofs in `musician_data.gd` (Freddie Mercurial, Dave Grohlnut, Flea Market, Jimi Hendrinks...) |
| Instruments per member, upgradeable | `scripts/data/instrument_data.gd`, 8 tiers per role (Biscuit-Tin Kit → The Grohlnut Signature Kit) |
| Contentment, "how easy to please" (temperament), complaints, gifts and bonuses | `WeekSim._happiness`, complaint events, Band page *Treat* |
| Weekly updates | HQ *Weekly Update* card (optional pop-up in Settings) |
| Interviews scaling from the school paper to global TV | `MediaData.OUTLETS`, with a choice of tone: Humble / Cocky / Mysterious / Controversial |
| Rehearsing, potential caps, rare breakthroughs | `WeekSim._train` |
| Funds, Fans, Listeners, Genre, Fame, Lifespan (per member, ★ for originals) | HQ top bar, Fans page and Band page |
| Monthly gig: book 1 of 2–3 offers, or skip (costs fans); sometimes no venue will have you | Gigs page, `WeekSim.generate_gig_offers` |
| Gig-night splash: crowd breakdown, crowd and critic ratings, conversions | `EventView._gig` + `StageArt`: a generated stage scene per venue size (village hall with bunting and a tea urn, pub with a bar and neon sign, theatre with curtains, arena with rigs and screens, stadium with roof, pyro, phone lights and pints in the air; a pyramid stage at the festival). Crowd density matches attendance |
| Signing at or below asking price depending on contentment | Negotiation dialog (`MusicianView.open_offer`) |
| Famous enough: stars approach you at up to 50% off | `Events._star_offer` |
| Fortnightly newspaper; you start in the small print and work up to the headline | `Events.queue_news`, `EventView._news` |
| Rival bands (spoofs and locals) in your genre and fame range | `scripts/data/band_data.gd`, Scene page |
| Producers (rubbish to genius), the It Factor, local (Top 10) and national (Top 30) charts, a weekly position with movement, dropped singles shown for one more week, archive | `Charts`, producer/name events, Charts and Releases pages |
| Two Top-20 singles → album deal, album sales worth 5× | `Events` label offer, Album Top 20 |
| Documentary and concert film deals | `Events.roll_weekly` |
| Fans collapsing → members leave (with 2–3 replacements offered) or the band splits (game over) | `WeekSim._check_endings`, `Events.queue_member_left` |
| Final Tour (6 months, bigger crowds and merch) → retirement | Optional. Home page once eligible (10 years together, fame 35+); otherwise carry on as long as the band lasts |
| Name the band: 4 genre-appropriate suggestions or your own | `scripts/screens/band_name_screen.gd`, `NameData` |

### The public base

The audience is **~29,000 named people** across 9 regions, simulated individually
(`scripts/sim/public.gd`, data in `scripts/data/region_data.gd`).

| Region | Cities (people) |
|---|---|
| Northwest England | Manchester (~1,400), Liverpool (~1,400), Preston (~1,000) |
| Northeast England | Newcastle (~1,200), Sunderland, Middlesbrough |
| Midlands | Birmingham (~1,400), Nottingham, Leicester |
| Southeast England | Brighton, Southampton, Portsmouth |
| Southwest England | Bristol, Plymouth, Bournemouth |
| Wales | Cardiff (~1,200), Swansea, Newport |
| Ireland | Dublin (~1,200), Belfast, Cork |
| Scotland | Glasgow (~1,200), Edinburgh, Aberdeen |
| London | City of London (~3,000, ±10% each game) |

Each person has a first name, gender, age, favourite and second-favourite genre,
gig likelihood, **variance** (appetite for new music; younger people run higher),
**loyalty** (how much bad stuff they'll put up with; older people run higher) and a
**fanatic** score (0–100) for your band. Each city has its own scene, led by a different genre
(Birmingham metal, Manchester Britpop, Nottingham grunge, Belfast punk, Bristol alt rock…),
and every game shakes the scenes up a little so no two maps sound the same.

- **Fan ladder:** Not a fan → Listener → Regular listener → Fan → Super fan (needs
  six months as a fan). Real fans track how many months they've been a fan.
- **Home city:** chosen at setup. Bigger cities have more potential fans but
  rehearsal rent and ordinary venues cost more (×1.0 to ×1.83).
- **Spreading:** Local → Regional (25 real fans at home) → National (a regional
  following, or a national chart hit). Gig offers start coming from other cities.
- **Gigs:** every fan and listener decides whether to come, based on tier, gig
  likelihood and distance (super fans travel; listeners rarely do). The crowd's
  verdict changes how each attendee feels; good walk-ins become listeners.
- **Fans page:** the ladder, your reach, a **Top Fans** table (name, how long
  they've been a fan, home city) once you have more than 25 real fans, fan
  demographics, and a city-by-city breakdown.
- **Scale:** the UK has ~10 million music lovers. Each group (listeners, fans…)
  is counted in bands like income tax: the first 99 people are one real person
  each, then ×2, ×5, ×10 and so on up the curve, so 29,000 people can fill Wombley
  without small numbers ever jumping. The Fans page shows the table.
- **Saving:** traits are regenerated from a seed; only feelings are saved
  (compressed), adding ~10–50 KB.

### Extras I added

- **Weekly focus**: Rehearse / Write Songs / Busk / Odd Jobs / Promote / Chill Out. Odd Jobs (car washes, cricket club dos, mates' weddings) pays tips when money is tight, and skint bands get offered the odd free favour gig. This gives every week a meaningful choice, and a way to earn your first few quid.
- **Demo songs**: Write Songs weeks produce whole demos (each with a quality). Your best ten make up the live set, a single is recorded from your best demo and an album from your best ten, which then leave the bank.
- **Fatigue**: grinding without rest wears the band down. Chill weeks matter.
- **Manager perks**: each manager has one trick (Barry's *Silver Tongue*, Zed's *Gone Viral*, Bernie's *Gear Head*...). Poorer managers get stronger perks.
- **Venue expectations**: crowds at bigger venues expect more, so booking above your level is a gamble.
- **Gig clashes**: a rival in your genre playing across town can pinch your crowd.
- **Genre trends** that shift monthly (Scene page). Seven genres: Rock, Heavy Metal, Grunge, Punk, Britpop, Indie and Alt Rock. Every musician has a favourite and a second favourite; either one matching the band's genre makes them play better and stay happier.
- **Song feel**: when you name a single or album you set its feel, from Poppy (fast climber, broad appeal, may annoy purists, occasionally a sleeper hit) to Dial Up To 11 (slow burner, genre lovers adore it, love-it-or-hate-it).
- **Charts**: National Top 30, Local Top 10, Album Top 20, and a record book of the most weeks at No.1. Charts are ranked on weekly sales (shown on the chart page); a new release charts once its first week of sales is in. Titles never appear twice in the charts.
- **The critic** is tougher than the crowd and always has one piece of advice. A bad review hardly matters for a new band (it's still a mention in the paper), but once you're famous a three-star review costs you.
- **Random events**: dead vans, flooded rehearsal rooms, viral clips, advert offers, dodgy kebabs.
- **Member fame**: each member has their own fame. Singers catch the most spotlight. Past 55, famous members start doing things: dressing-room demands, tabloid scandals, solo-album rumours… or opening a school, fronting a charity single, speaking up for a country nobody covers. Happy members lean towards the good stuff.
- **Hidden potential**: you see a range until someone joins (Jam the *Talent Spotter* sees it exactly).
- **Treat the band**: a Night on the Town or a Spa Weekend lifts everyone at once (Band page), alongside gifts and bonuses for individuals.
- **New talent every January**: young hopefuls join the market and the oldest free agents retire, with an inbox tip about one to watch.
- **Hall of Fame** with a legacy score, plus three difficulty levels. A career keeps the difficulty it started on.

---

## Project layout

```
project.godot            Godot 4.7 project (autoloads: Settings, Data, Game)
export_presets.cfg       PC + mobile + web export presets
scenes/main.tscn         The only scene; everything else is built in code
assets/fonts/            Bebas Neue, Barlow, Barlow Condensed, Playfair Display (OFL)
scripts/
  autoload/              settings.gd, data.gd (databases + generators), game.gd (state, actions, save/load)
  data/                  All static content: managers, venues, instruments, musicians, bands, names, media
  sim/                   week_sim.gd (weekly tick), charts.gd, events.gd
  ui/                    Theme, icons, portraits, stage art, widgets, modals (event_view.gd)
  screens/               Menu, info, settings, hall of fame, setup steps, HQ, end
  pages/                 HQ pages: home, band, talent, gigs, rehearsal, charts, releases, scene, inbox
  dev/auto_player.gd     A bot manager used by the tests
tests/                   Headless balance test + portrait sheet (excluded from exports)
tools/version.sh         Version numbers (see "Versions"); git hooks in .githooks/
```

### Design and performance notes

- **Almost no image assets**: apart from the Badger-soft logo (`assets/images`), icons, portraits, the stage and the newspaper are vector
  SVG generated in code and rasterised once (cached), so they're sharp on any screen
  and the exported game is under 1 MB.
- **Low-processor mode** is on: the game only redraws when something changes, which
  is kind to phone batteries.
- UI is plain Godot `Control` containers with one code-built `Theme` (`ui_theme.gd`),
  so restyling is done in one place.

## Versions

Band Manager 27 uses **MAJOR.MINOR.PATCH** version numbers, shown on the main menu
(and in the pause menu). See `CHANGELOG.md` for what changed in each one.

| Part | When it goes up | Example |
|---|---|---|
| MAJOR | Big milestones (1.0.0 = the first full release) | 0.9.4 → 1.0.0 |
| MINOR | New features or content | 0.8.3 → 0.9.0 |
| PATCH | Fixes and tweaks: **every commit** gets one automatically | 0.8.0 → 0.8.1 |

```bash
tools/version.sh install-hooks            # once per clone: turns on the automatic patch bump
tools/version.sh                          # show the current version
tools/version.sh bump minor "Tour buses"  # a feature release (adds a CHANGELOG heading)
tools/version.sh bump major "Release"     # a milestone
```

With the hooks on, each commit's patch number goes up by one (unless the commit already
changes the version), the commit message gets a `Version: x.y.z` line, and feature releases
(x.y.0) get a git tag (push them with `git push --follow-tags`). The number is written into
`project.godot` and every export preset (Android's version code is MAJOR×10000 + MINOR×100 + PATCH).
Commits made from a tool that skips git hooks simply keep the previous number until the next one.

## Testing

```bash
# Balance: a bot plays whole careers headless and prints progress
godot --headless --path . res://tests/sim_test.tscn -- --weeks=400 --runs=4
#   --neglect      a lazy manager (exercises complaints, quitting, break-ups)
#   --tour=250     announce the Final Tour at week 250 (exercises retirement)

# Screenshot tour of every screen and modal (needs a display, or xvfb-run)
godot --path . -- --autotest --out=res://tests/shots
#   --uiscale=3    test the XL interface size (narrow phone layouts)
#   --monkey --steps=3000   press random buttons to smoke-test every UI callback
#   --gigshots              play a career and capture gig night at a small, medium and big venue
#                           (use --resolution 1440x1900 to fit the whole screen)

# Regression checks for the P1 fixes in TODO.md (saves, charts, begging, toasts, NEXT WEEK, fonts)
godot --headless --path . res://tests/p1_test.tscn

# Regression checks for the P2 fixes (event ids, seeded replays, new talent,
# saving less often, crowd maths, modals, tooltips, empty states)
godot --headless --path . res://tests/p2_test.tscn

# Public base performance and save size
godot --headless --path . res://tests/perf_check.tscn

# Soak test: many full careers (bot, lazy and chaos managers) with invariant
# checks every week and a save/load round trip every 50 weeks
godot --headless --path . res://tests/soak_test.tscn -- --careers=12 --weeks=600 --seed=1
#   --style=bot|lazy|chaos|mixed   --autosave (keep weekly autosaves on)

# Where the time goes in a late-career week (and the UI's heavy calls)
godot --headless --path . res://tests/profile_week.tscn -- --warmup=400 --weeks=100
```

Running several headless tests at once? Give each its own `XDG_DATA_HOME` so they
don't share one `user://` save.

The review of v0.12.0 (bugs, speed-ups, dead and duplicate code) is in
[TODO.md](TODO.md), with ideas for later in [GAMEPLAY_SUGGESTIONS.md](GAMEPLAY_SUGGESTIONS.md).

## Credits

Game design and code by Badger-soft. Fonts: Bebas Neue, Barlow, Barlow Condensed and
Playfair Display, all under the SIL Open Font License (see `assets/fonts/`). The ★ and ♥
symbols come from DejaVu Sans (Bitstream Vera licence, `assets/fonts/LICENSE-BM27Symbols.txt`).
All bands, musicians, venues, albums and publications are fictional parodies.
No badgers were harmed.
