# Band Manager 27: gameplay suggestions

These are ideas, not bugs; the bug list is TODO.md. I've kept only ideas that
I think would really change how the game plays, mostly the mid-to-late
career, where the soak runs showed the game flattening out. Each one notes
what problem it solves and how much work it is.

**Effort**

| Size | Meaning |
| --- | --- |
| S | about a day |
| M | a few days |
| L | a week or more |

## What the soak runs showed

In 40-year bot careers the early game is busy and the late game goes quiet:
- money piles up into the billions with nothing to spend it on;
- the local rivals all sit at the same fame;
- the talent market grows old;
- every month looks like the last.

The first five ideas go after that. Since v0.12.3 the talent market renews
itself each year and local rivals rise and fall (TODO, P2 Long careers); the
money and sameness problems are still open.

---

## 1. New talent every year (M)
**Done in v0.12.3** as part of the P2 fixes: 4–6 hopefuls per role each
January, retirements, a cap on the pool, and a "One to watch" inbox note.
Scouting stories built on it are still open.

At the moment the 200 musicians are created once and only get older.

- **Each January,** 15–25 young hopefuls (16–22, low skill, high potential)
  arrive from music colleges and pub scenes, and the oldest free agents
  retire.
- **"One to watch" inbox note** about a teen prodigy in your region. This
  creates scouting stories ("sign them now, cheap, or pay ten times more in
  three years").
- **Fixes** the market quietly running out of free hopefuls in long careers.

## 2. Things worth spending money on late in a career (M)
By year 10 the bank balance stops meaning anything. Add big, optional,
visible purchases:

| Purchase | Effect |
| --- | --- |
| **Own studio** | No rent, better demo quality, can be hired out for income. |
| **Tour bus or crew** | Less fatigue from gigs and promotion. |
| **Music video budget** (per single) | Spend more for a bigger first week and more listeners. Works with song feel. |
| **PR agency retainer** | Monthly fee: fewer bad-press events, better interview rolls. |
| **Your own label** (end game) | Sign one of the local rival bands. Their releases earn you a cut and feed into the legacy score. |

## 3. Rivals that live and die (M)
At the moment rival fame wanders up to a cap. Instead:
- **Local rivals can break through** (they move to the national chart and
  send a "they used to support us" news item) **or split up** (their
  members join the free-agent pool).
- **New bands form** to replace them, so the scene keeps changing.
- **A named nemesis band** that releases in the same week as you, with chart
  battles reported in the paper. This is especially good for the
  **Christmas No.1 race** (see 6).

## 4. Comebacks and reunions (S–M)
A peak that never decays (see TODO) makes a slump permanent. Make the slump a
story instead:
- **Comeback single:** after a long slump, offer a "comeback" release with a
  one-off boost if it's good.
- **Reunion tour:** after a split ending, years later in game time, offer to
  re-form the original line-up for one last run. This gives a second chance
  at the legacy score.

## 5. Festival season (M)
Summer (June–August) brings festival offers alongside the monthly gig:
- **Small stage, second stage, headliner,** booked against fame and recent
  releases.
- **Weather rolls** like busking: mud, heatwave, a legendary rain-soaked set.
- **A great festival set spreads you nationally** (everyone is there),
  whereas a normal gig is local. Gives the year a rhythm.

## 6. The Christmas No.1 (S)
A very British, very fun yearly event:
- **From November,** the paper tracks "the race for Christmas No.1".
- **Release a single** in the first two weeks of December to enter.
- **Novelty and charity records** from the rivals join the race.
- **Winning** is a record-book entry and a big fame bump.
- Mostly content plus a flag check in the weekly chart update.

## 7. Choosing the set list (M)
Gig nights are currently automatic. Before a gig, let the player pick what
to play:
- **Old hits:** the crowd knows them, so a safer rating.
- **New demos:** riskier, but a good reaction raises that song's quality
  before release.
- **One cover:** walk-ins love it.

This ties demos, releases and gigs together and gives the monthly gig a real
decision.

## 8. Band chemistry (M)
Members have temperaments, but not relationships.
- **Pairs can click** (a songwriting partnership with faster demos) **or
  clash** (complaints come in pairs, and a "sack one of them" event).
- **Shown as small links** between the cards on the Band page.
- **Makes recruiting** about more than skill and price.

## 9. A career graph (S)
The end screen and Hall of Fame give totals.
- **Store one small sample each month:** fame, fans, listeners, funds, chart
  peak.
- **Draw a line chart** on the end screen and on a "History" tab under
  Releases.
- **Players love seeing the shape of their career,** including the slump and
  the comeback.
- **Cheap to store:** 12 numbers a year.

## 10. Seeded careers and a daily challenge (S, after the RNG fix)
Runs can be reproduced since v0.12.3 (TODO, P2 "Runs can't be reproduced"),
so this is ready to build:
- **"Daily gig":** everyone gets the same city, manager and starting
  musicians that day.
- **A career code** players can share ("try BM27-7G4K: Swansea, Barry,
  Hardcore").
- **Compare legacy scores.** Good for replay value on web and mobile, where
  people play in short sessions.

## 11. Save export and import (S, mainly for web and mobile)
Web saves live in the browser's IndexedDB. Clearing site data, private mode
or a new device loses everything.
- **"Export save"** gives a file, or a copy-paste code on web.
- **"Import save"** loads it.
- **This also lets players move a career** from phone to PC.
- **Much easier with the binary save** (P1-2 in TODO), which is about
  150 KB compressed.

## 12. Short milestones (S)
A light achievements list:
- "First paid gig", "Sold out a 1,000-cap room", "Top 10 single",
  "10 weeks at No.1", "Survived a bust-up", "Headlined a festival".
- **Shown with dates on the end screen,** and counted in the Hall of Fame.
- **Gives early players short-term goals** before the long fame climb takes
  over.

---

## Considered and left out
These sound fun but would add complexity without enough payoff right now:
- **International touring:** you said earlier it should wait until later.
  The suggestions above keep that door open; for example, a festival circuit
  abroad could be the first step.
- **Real-time gig mini-game:** it doesn't fit the weekly management pace.
- **Social media simulation:** it mostly duplicates promotion and interviews.
