extends Node
## Game autoload: the whole state of a run, the player's actions,
## derived stats and save/load. The weekly simulation lives in WeekSim,
## the charts in Charts and the event logic in Events.

signal changed
signal toast(text: String, kind: String)

## Saves are binary and zstd-compressed: exact (JSON rounds floats) and
## about a third of the size. Older JSON saves still load.
const SAVE_PATH := "user://bm27_save.dat"
const OLD_SAVE_PATH := "user://bm27_save.json"
const HOF_PATH := "user://bm27_halloffame.json"
const SAVE_VERSION := 5
const ROLES := ["vocals", "guitar", "bass", "drums"]
## A Final Tour is optional and only possible after ten years together;
## otherwise a band can carry on for as long as it lasts.
const FINAL_TOUR_MIN_WEEKS := 10 * U.WEEKS_PER_YEAR
const FINAL_TOUR_LENGTH := 24

# ------------------------------------------------------------------- state
var active := false
var week := 1
var manager_id := ""
var manager_choices: Array = []
var funds := 0.0
var band_name := ""
var genre := "rock"
var musicians: Dictionary = {}
var lineup: Dictionary = {"vocals": "", "guitar": "", "bass": "", "drums": ""}
var practice_idx := 0
var focus := "rehearse"
var public: Public
var base_city := -1
## Fans (fan + super fan) and listeners (listener + regular), in real people.
var true_fans: float:
	get:
		return public.real_at_least(Public.FAN) if public else 0.0
var listeners: float:
	get:
		return public.real_at_least(Public.LISTENER) - public.real_at_least(Public.FAN) if public else 0.0
var buzz := 0.0
var peak_reach := 16.0
var formed_week := 0
## Demo songs the band has written: each is a quality score (0-100).
## Singles and albums are recorded from the best of them.
var demos: Array = []
var demo_progress := 0.0   # how far through writing the next demo (0-1)
var gig_offers: Array = []
var gig_cities: Dictionary = {}  # str(venue idx) -> city idx for this month's offers
var gig_booked := -1
var gig_city := -1
var gig_month := -1
var gig_skipped := false
var gig_history: Array = []
var releases: Array = []
var chart_nat: Array = []
var chart_local: Array = []
var chart_album: Array = []
var chart_records: Dictionary = {}   # "single"/"album" -> {"title|artist": {title, artist, weeks, first, last, player}}
var rivals: Array = []
var trends: Dictionary = {}
var inbox: Array = []
var queue: Array = []
## The event on screen: out of the queue but not finished with yet. It is
## saved at the front of the queue, so quitting mid-choice doesn't lose it.
var current_event: Dictionary = {}
## Something has changed since the last save (so a focus-out has to save).
var _unsaved := false
var report: Dictionary = {}
var stats: Dictionary = {}
var flags: Dictionary = {}
var last_gig_rating := 0.0
var last_gig_week := -99
var used_titles: Array = []
var game_over := false
var end_reason := ""
var next_uid := 1
## The career's difficulty (Settings.DIFFICULTY_NAMES), fixed when it starts.
## The setting only picks the difficulty of the next new career.
var difficulty := 1


# =================================================================== setup

func _ready() -> void:
	# Anything that changes what the UI shows changes what a save holds.
	changed.connect(func(): _unsaved = true)


func new_game() -> void:
	active = true
	week = 1
	manager_id = ""
	var pool: Array = Data.managers.duplicate()
	pool.shuffle()
	manager_choices = pool.slice(0, 4).map(func(m): return m.id)
	funds = 0.0
	band_name = ""
	genre = "rock"
	musicians.clear()
	for m in Data.build_musicians():
		musicians[m.id] = m
	lineup = {"vocals": "", "guitar": "", "bass": "", "drums": ""}
	practice_idx = 0
	focus = "rehearse"
	public = Public.new()
	public.generate(randi() % 2000000000)
	base_city = -1
	buzz = 0.0
	peak_reach = 16.0
	formed_week = 0
	demos = [randf_range(12.0, 22.0), randf_range(12.0, 22.0)]
	demo_progress = 0.0
	gig_offers = []
	gig_cities = {}
	gig_booked = -1
	gig_city = -1
	gig_month = -1
	gig_skipped = false
	gig_history = []
	releases = []
	inbox = []
	queue = []
	current_event = {}
	report = {}
	stats = STAT_DEFAULTS.duplicate(true)
	flags = FLAG_DEFAULTS.duplicate(true)
	last_gig_rating = 0.0
	last_gig_week = -99
	used_titles = []
	game_over = false
	end_reason = ""
	next_uid = 1
	difficulty = Settings.difficulty
	chart_records = {}
	rivals = []
	for r in BandData.RIVALS:
		rivals.append({"name": r.name, "genre": r.genre, "fame": float(r.fame), "local": false})
	for r in BandData.LOCAL:
		rivals.append({"name": r.name, "genre": r.genre, "fame": randf_range(2.0, 28.0), "local": true,
			"city": randi() % public.cities.size()})
	trends = {}
	for g in Data.genres:
		trends[g.id] = randf_range(0.88, 1.12)
	Charts.init_charts()
	changed.emit()


func choose_manager(id: String) -> void:
	manager_id = id
	funds = float(Data.manager(id).funds)
	genre = Data.manager(id).genre
	changed.emit()


func manager() -> Dictionary:
	return Data.manager(manager_id)


func has_perk(perk: String) -> bool:
	return manager_id != "" and manager().perk == perk


## Choose the home city. Bigger cities have more potential fans but
## pricier rehearsal rooms and venues.
func set_base_city(c: int) -> void:
	base_city = c
	public.set_base(c)
	changed.emit()


func city_name(c: int = -1) -> String:
	if c < 0:
		c = base_city
	return public.city_name(c) if c >= 0 else "Badgerton"


func city_cost(c: int = -1) -> float:
	if c < 0:
		c = base_city
	return public.city_cost(c) if c >= 0 else 1.0


## Fills {city} and {region} placeholders in names and stories.
func cityize(s: String) -> String:
	if not s.contains("{"):
		return s
	var region: String = public.regions[public.region_of(base_city)].short if base_city >= 0 else "Regional"
	return s.replace("{city}", city_name()).replace("{region}", region)


func reach_stage() -> int:
	return public.stage if public else 0


func reach_label() -> String:
	if base_city < 0:
		return ""
	match public.stage:
		0: return "Local · %s" % city_name()
		1: return "Regional · %s" % public.regions[public.region_of(base_city)].short
	return "National"


## Which city a gig venue is in this month.
func gig_city_of(idx: int) -> int:
	var v := Data.gig_venue(idx, false)
	if RegionData.VENUE_CITY.has(v.id):
		return public.find_city(RegionData.VENUE_CITY[v.id])
	if gig_booked == idx and gig_city >= 0:
		return gig_city
	return int(gig_cities.get(str(idx), base_city))


func set_practice(idx: int) -> bool:
	var v := Data.practice_venue(idx)
	if idx > practice_idx and funds < rent_of(idx):
		return false
	practice_idx = idx
	add_inbox("Moved rehearsals", "The band now rehearses at %s." % v.name, "venue")
	changed.emit()
	return true


func rent_of(idx: int) -> float:
	var r: float = Data.practice_venue(idx).rent * city_cost()
	if has_perk("diy"):
		r *= 0.7
	return round(r)


## Finish setup: name the band and start the clock.
func form_band(name: String, genre_id: String) -> void:
	band_name = name.strip_edges()
	if band_name == "":
		band_name = "The Unnamed"
	genre = genre_id
	formed_week = week
	public._ensure_taste(genre)
	public.seed_first_fans(4, 12)
	for role in ROLES:
		var m := member(role)
		if not m.is_empty():
			m.original = true
			m.joined = week
	Charts.weekly_update(false)
	WeekSim.generate_gig_offers()
	add_inbox("The band is born!", "%s have officially formed. Mum has bought a T-shirt. Now let's get famous." % band_name, "star")
	save_game()
	changed.emit()


# ================================================================ getters

func uid(prefix: String) -> String:
	next_uid += 1
	return "%s%d" % [prefix, next_uid]


func member(role: String) -> Dictionary:
	var id: String = lineup.get(role, "")
	if id == "" or not musicians.has(id):
		return {}
	return musicians[id]


func members() -> Array:
	var out: Array = []
	for role in ROLES:
		var m := member(role)
		if not m.is_empty():
			out.append(m)
	return out


func band_complete() -> bool:
	return members().size() == 4


func is_formed() -> bool:
	return formed_week > 0


func band_age() -> int:
	return 0 if formed_week == 0 else week - formed_week


func tenure(m: Dictionary) -> int:
	return maxi(0, week - int(m.joined))


func reach() -> float:
	return true_fans + listeners


## Fame is mostly about real fans; casual listeners count for much less.
func fame_base() -> float:
	var x := true_fans * 20.0 + listeners * 0.5
	return clampf((log(1.0 + x) / log(10.0) - 1.5) / 6.0 * 100.0, 0.0, 100.0)


func fame() -> float:
	return clampf(fame_base() + buzz, 0.0, 100.0)


func fame_label(f: float = -1.0) -> String:
	if f < 0.0:
		f = fame()
	if f < 10.0: return "Unknown"
	if f < 25.0: return "Local Buzz"
	if f < 40.0: return "Scene Favourites"
	if f < 55.0: return "Regional Stars"
	if f < 70.0: return "National Name"
	if f < 85.0: return "Household Name"
	return "Global Icons"


## Expected crowd from fans and listeners alone for a venue in a city (real
## people). Venues use this to decide whether to book you.
func expected_crowd(idx: int, city: int = -1) -> float:
	var v := Data.gig_venue(idx, false)
	if city < 0:
		city = gig_city_of(idx)
	var crowd := public.gig_crowd(city, WeekSim.travel_factor(v.tier), is_final_tour(), true)
	return public.real_of(crowd.counts).total


func trend(g: String = "") -> float:
	if g == "":
		g = genre
	return trends.get(g, 1.0)


func value_of(m: Dictionary) -> int:
	return Data.musician_value(m)


func inst_bonus(m: Dictionary) -> int:
	return InstrumentData.BONUS[clampi(int(m.inst), 0, 7)]


## Effective on-stage contribution of one musician.
func effective_skill(m: Dictionary) -> float:
	return (float(m.skill) + inst_bonus(m)) * (0.8 + 0.4 * float(m.happy) / 100.0)


## Overall band performance score (roughly 0-120).
func band_score() -> float:
	var total_w := 0.0
	var s := 0.0
	var tenure_sum := 0.0
	var genre_bonus := 0.0
	for role in ROLES:
		var w: float = InstrumentData.ROLE_WEIGHT[role]
		total_w += w
		var m := member(role)
		if m.is_empty():
			continue
		s += effective_skill(m) * w
		tenure_sum += tenure(m)
		genre_bonus += [0.0, 1.0, 1.5][genre_match(m)]
	var base := s / total_w
	var chem := minf(6.0, tenure_sum / 4.0 / 8.0)
	var mgr := 3.0 if (manager_id != "" and manager().genre == genre) else 0.0
	return base + chem + setlist_strength() * 0.06 + mgr + genre_bonus


## 2 = their favourite genre is the band's, 1 = their second favourite is, 0 = neither.
func genre_match(m: Dictionary, g: String = "") -> int:
	if g == "":
		g = genre
	if m.genre == g:
		return 2
	if str(m.get("genre2", "")) == g:
		return 1
	return 0


# ================================================================ demos

const MAX_DEMOS := 30


## How strong a live set the band can play from its demos (0-100):
## the average of the best ten, scaled down if there aren't eight yet.
func setlist_strength() -> float:
	if demos.is_empty():
		return 0.0
	var best := _sorted_demos().slice(0, 10)
	var avg := 0.0
	for q in best:
		avg += float(q)
	avg /= best.size()
	return avg * minf(1.0, demos.size() / 8.0)


func best_demo() -> float:
	return float(_sorted_demos()[0]) if not demos.is_empty() else 0.0


func _sorted_demos() -> Array:
	var d := demos.duplicate()
	d.sort_custom(func(a, b): return float(a) > float(b))
	return d


## Removes the best n demos (they become a record) and returns them.
func take_demos(n: int) -> Array:
	var d := _sorted_demos()
	var taken := d.slice(0, n)
	demos = d.slice(n)
	return taken


func add_demo(q: float) -> void:
	demos.append(q)
	if demos.size() > MAX_DEMOS:
		demos = _sorted_demos().slice(0, MAX_DEMOS)


static func demo_word(q: float) -> String:
	if q >= 85.0:
		return "a future classic"
	if q >= 70.0:
		return "great"
	if q >= 50.0:
		return "strong"
	if q >= 30.0:
		return "decent"
	return "rough"


func avg_happiness() -> float:
	var ms := members()
	if ms.is_empty():
		return 50.0
	var t := 0.0
	for m in ms:
		t += float(m.happy)
	return t / ms.size()


func happiness_word(h: float) -> String:
	if h >= 80: return "Ecstatic"
	if h >= 62: return "Happy"
	if h >= 45: return "Content"
	if h >= 28: return "Grumbling"
	if h >= 12: return "Fed Up"
	return "Leaving"


func temperament_word(ease: int) -> String:
	return ["", "Diva", "Demanding", "Moody", "Easygoing", "Chilled"][clampi(ease, 1, 5)]


func is_final_tour() -> bool:
	return int(flags.final_tour_start) >= 0


func final_tour_weeks_left() -> int:
	if not is_final_tour():
		return 0
	return maxi(0, int(flags.final_tour_start) + FINAL_TOUR_LENGTH - week)


func can_start_final_tour() -> bool:
	return is_formed() and not is_final_tour() and band_age() >= FINAL_TOUR_MIN_WEEKS and fame() >= 35.0


func date_label() -> String:
	return U.date_label(week)


# =========================================================== money helpers

func spend(amount: float, what: String = "") -> bool:
	if amount <= 0.0:
		return true
	if funds + 0.001 < amount:
		toast.emit("Not enough funds for %s." % (what if what != "" else "that"), "bad")
		return false
	funds -= amount
	stats.spent = float(stats.spent) + amount
	_unsaved = true
	return true


func earn(amount: float) -> void:
	if amount <= 0.0:
		return
	funds += amount
	stats.earned = float(stats.earned) + amount
	_unsaved = true


func gear_price(cost: float) -> float:
	var c := cost
	if has_perk("gearhead"):
		c *= 0.75
	if has_perk("diy"):
		c *= 0.9
	return round(c)


func venue_hire(idx: int) -> float:
	var v := Data.gig_venue(idx, false)
	var c: float = v.hire
	if not RegionData.VENUE_CITY.has(v.id):
		c *= city_cost(gig_city_of(idx))
	if has_perk("posh"):
		c *= 0.85
	return round(c)


# ============================================================ talent market

## Musicians on the market for a role: the ones you can afford, best first,
## plus a couple you can't quite afford yet to aim for.
func market(role: String) -> Array:
	var f := fame()
	var month: int = U.date(week).month_idx
	var affordable: Array = []
	var dreams: Array = []
	var scout := has_perk("scout")
	var cap := 9 if scout else 7
	# Availability rotates monthly: not everyone is looking for a band.
	var avail_pct := 82 if scout else 70
	var val := {}   # id -> value, worked out once (it uses pow)
	for id in musicians:
		var m: Dictionary = musicians[id]
		if m.role != role or m.status != "free" or bool(m.grudge):
			continue
		if int(m.tier) > 0 and f < float(m.min_fame):
			continue
		if absi(hash(str(id) + ":" + str(month))) % 100 >= avail_pct:
			continue
		var v := value_of(m)
		val[id] = v
		if v <= funds:
			affordable.append(m)
		else:
			dreams.append(m)
	affordable.sort_custom(func(a, b): return val[a.id] > val[b.id] if val[a.id] != val[b.id] else float(a.skill) > float(b.skill))
	dreams.sort_custom(func(a, b): return val[a.id] < val[b.id])
	# At most two free hopefuls, so a tight budget still shows the best paid
	# players it can stretch to.
	var paid: Array = affordable.filter(func(m): return val[m.id] > 0)
	var free: Array = affordable.filter(func(m): return val[m.id] == 0)
	var out: Array = paid.slice(0, cap - mini(2, free.size())) + free.slice(0, 2)
	# Make sure a free hopeful is always available so nobody gets stuck.
	if not out.any(func(m): return value_of(m) == 0):
		for id in musicians:
			var m: Dictionary = musicians[id]
			if m.role == role and m.status == "free" and not bool(m.grudge) and value_of(m) == 0:
				out.append(m)
				break
	return out + dreams.slice(0, 3)


## Can the player see this musician's exact potential?
func knows_potential(m: Dictionary) -> bool:
	return m.status == "band" or has_perk("scout")


func potential_range(m: Dictionary) -> Vector2i:
	var p := float(m.pot)
	if knows_potential(m):
		return Vector2i(int(round(p)), int(round(p)))
	var spread := 8.0
	var off := float(absi(hash(m.id)) % 7) - 3.0
	return Vector2i(int(clampf(p - spread + off, m.skill, 99)), int(clampf(p + spread + off, m.skill, 99)))


## Offer a fee. Returns {ok: bool, text: String}.
func make_offer(id: String, amount: float) -> Dictionary:
	var m: Dictionary = musicians[id]
	if int(m.cooldown) > week:
		return {"ok": false, "text": "%s isn't answering your calls right now." % m.name}
	if amount > funds:
		return {"ok": false, "text": "You can't afford that offer."}
	var ask := float(value_of(m))
	var accept := true
	if amount < ask:
		var ratio := amount / maxf(1.0, ask)
		var min_ratio := 0.62 + float(m.happy) / 100.0 * 0.3
		if has_perk("silver"):
			min_ratio -= 0.12
		var p := clampf((ratio - min_ratio) / maxf(0.01, 1.0 - min_ratio), 0.0, 1.0) * 0.9
		if has_perk("silver"):
			p += 0.15
		accept = randf() < p
	if not accept:
		m.cooldown = week + 3
		m.happy = maxf(0.0, float(m.happy) - 4.0)
		return {"ok": false, "text": "%s laughed and hung up. Try again in a few weeks, or offer more." % m.name}
	sign_musician(id, amount)
	return {"ok": true, "text": "%s has joined the band!" % m.name}


func sign_musician(id: String, fee: float) -> void:
	var m: Dictionary = musicians[id]
	if fee > 0.0:
		spend(fee, "signing")
	var old := member(m.role)
	if not old.is_empty():
		_release(old, "replaced by %s" % m.name)
	m.status = "band"
	m.joined = week
	m.original = not is_formed()
	m.happy = clampf(maxf(float(m.happy), 60.0) + 8.0, 0.0, 100.0)
	m.last_complaint = week
	lineup[m.role] = id
	stats.hired = int(stats.hired) + 1
	if is_formed():
		add_inbox("New %s" % InstrumentData.ROLE_NAMES[m.role].to_lower(), "%s has joined %s." % [m.name, band_name], "userPlus")
	changed.emit()


func _release(m: Dictionary, why: String) -> void:
	m.status = "free"
	m.grudge = true
	m.cooldown = week + 12
	m.happy = 35.0
	if lineup.get(m.role, "") == m.id:
		lineup[m.role] = ""
	if is_formed():
		add_inbox("%s has gone" % m.name, "%s is no longer in the band (%s)." % [m.name, why], "userX")


func sack(role: String) -> void:
	var m := member(role)
	if m.is_empty():
		return
	if bool(m.original) and is_formed():
		public.lose(0.05, Public.FAN, 12.0)
	for other in members():
		if other.id != m.id and float(m.happy) > 50.0:
			other.happy = maxf(0.0, float(other.happy) - 3.0)
	_release(m, "sacked")
	changed.emit()


## Someone leaves of their own accord.
func member_quits(m: Dictionary) -> void:
	_release(m, "quit the band")
	m.grudge = true
	changed.emit()


func upgrade_instrument(role: String, tier: int) -> bool:
	var m := member(role)
	if m.is_empty() or tier <= int(m.inst):
		return false
	var item := Data.instrument(role, tier)
	var cost := gear_price(item.cost)
	if not spend(cost, item.name):
		return false
	var gained := tier - int(m.inst)
	m.inst = tier
	m.happy = clampf(float(m.happy) + 4.0 * gained, 0.0, 100.0)
	add_inbox("New gear!", "%s now plays a %s." % [m.name, item.name], "upgrade")
	changed.emit()
	return true


func gift_boost(m: Dictionary, base: float) -> float:
	return base * clampf(1.0 - float(m.gift_fatigue) / 40.0, 0.25, 1.0)


func give_gift(mid: String, gift_idx: int) -> String:
	var m: Dictionary = musicians[mid]
	var g: Dictionary = InstrumentData.GIFTS[gift_idx]
	if not spend(g.cost, g.name):
		return ""
	var boost := gift_boost(m, g.boost)
	m.happy = clampf(float(m.happy) + boost, 0.0, 100.0)
	m.gift_fatigue = float(m.gift_fatigue) + 8.0
	changed.emit()
	return "%s loved the %s. (+%d contentment)" % [m.name, g.name.to_lower(), int(round(boost))]


func band_treat_cost(idx: int) -> float:
	var t: Dictionary = InstrumentData.BAND_TREATS[idx]
	return roundf(float(t.cost) * maxi(1, members().size()) * city_cost() * (1.0 + fame() / 25.0) / 10.0) * 10.0


## Treat everyone at once. Returns the message to show ("" if unaffordable).
func treat_band(idx: int) -> String:
	var t: Dictionary = InstrumentData.BAND_TREATS[idx]
	if members().is_empty() or not spend(band_treat_cost(idx), t.name):
		return ""
	var total := 0.0
	for m in members():
		var boost := gift_boost(m, float(t.boost))
		m.happy = clampf(float(m.happy) + boost, 0.0, 100.0)
		m.gift_fatigue = float(m.gift_fatigue) + 5.0
		total += boost
	flags.fatigue = clampf(float(flags.get("fatigue", 0.0)) + float(t.fatigue), 0.0, 10.0)
	changed.emit()
	return cityize(str(t.result)) % int(round(total / members().size()))


## One-off cash bonus options for a musician: [[amount, boost], ...]
func bonus_options(m: Dictionary) -> Array:
	var v := maxf(100.0, float(value_of(m)))
	return [[roundf(maxf(40.0, v * 0.04) / 10.0) * 10.0, 7.0], [roundf(maxf(120.0, v * 0.12) / 10.0) * 10.0, 14.0],
		[roundf(maxf(300.0, v * 0.3) / 10.0) * 10.0, 24.0]]


func give_bonus(mid: String, amount: float, base_boost: float) -> String:
	var m: Dictionary = musicians[mid]
	if not spend(amount, "the bonus"):
		return ""
	var boost := gift_boost(m, base_boost)
	m.happy = clampf(float(m.happy) + boost, 0.0, 100.0)
	m.gift_fatigue = float(m.gift_fatigue) + 6.0
	changed.emit()
	return "%s pocketed %s with a grin. (+%d contentment)" % [m.name, U.money(amount), int(round(boost))]


## Roughly what switching genre would cost, in real fans and listeners.
func genre_change_cost(new_genre: String) -> Dictionary:
	var p := public.preview_genre_change(new_genre)
	var fw := true_fans / maxf(1.0, public.count_at_least(Public.FAN))
	var lw := listeners / maxf(1.0, public.count(Public.LISTENER) + public.count(Public.REGULAR))
	return {"fans": p.x * fw, "listeners": p.y * lw}


func change_genre(new_genre: String) -> void:
	if new_genre == genre:
		return
	var old := genre
	public.genre_shock(new_genre)
	for m in members():
		var now := genre_match(m, new_genre)
		if now == 2:
			m.happy = clampf(float(m.happy) + 10.0, 0.0, 100.0)
		elif now == 1:
			m.happy = clampf(float(m.happy) + 5.0, 0.0, 100.0)
		elif genre_match(m, old) > 0:
			m.happy = clampf(float(m.happy) - 8.0, 0.0, 100.0)
	genre = new_genre
	add_inbox("New direction", "%s have gone %s. Not everyone is pleased." % [band_name, Data.genre_name(new_genre)], "swap")
	changed.emit()


func set_focus(f: String) -> void:
	focus = f
	changed.emit()


func promote_cost() -> float:
	return roundf((20.0 + fame() * 4.0) / 5.0) * 5.0


# ===================================================================== gigs

func book_gig(idx: int) -> bool:
	if gig_booked >= 0 or not idx in gig_offers:
		return false
	var cost := venue_hire(idx)
	if not spend(cost, "the venue hire"):
		return false
	gig_booked = idx
	gig_city = gig_city_of(idx)
	gig_skipped = false
	add_inbox("Gig booked", "You've booked %s for the end of the month (%s)." % [Data.gig_venue(idx).name, U.money(cost)], "ticket")
	changed.emit()
	return true


func skip_gig_month() -> void:
	if gig_booked >= 0:
		return
	gig_skipped = true
	changed.emit()


## Rough attendance estimate shown before booking: [low, high]
func estimate_attendance(idx: int) -> Vector2i:
	var v := Data.gig_venue(idx)
	var c := gig_city_of(idx)
	var crowd := public.gig_crowd(c, WeekSim.travel_factor(v.tier), is_final_tour(), true)
	var expected: float = public.real_of(crowd.counts).total
	var w := WeekSim.walkin_range(v.tier)
	var walk := WeekSim.walk_in_base(v.cap, c, is_final_tour())
	var lo := expected * 0.8 + walk * w.x
	var hi := expected * 1.2 + walk * w.y
	return Vector2i(int(minf(lo, v.cap)), int(minf(hi, v.cap)))


func gig_income_per_head(idx: int) -> float:
	var v := Data.gig_venue(idx)
	var merch: float = v.merch * (1.5 if is_final_tour() else 1.0)
	return (float(v.ticket) + float(v.bar) * 0.5 + merch) * Settings.income_mult()


func start_final_tour() -> void:
	if not can_start_final_tour():
		return
	flags.final_tour_start = week
	for m in members():
		m.happy = clampf(float(m.happy) + 15.0, 0.0, 100.0)
	add_inbox("THE FINAL TOUR", "%s have announced their farewell tour. Six months, then the curtain falls. Every casual fan in the land wants a ticket." % band_name, "flag")
	changed.emit()


# ==================================================================== inbox

func add_inbox(title: String, body: String, icon: String = "mail", kind: String = "info") -> void:
	inbox.push_front({"week": week, "title": title, "body": body, "icon": icon, "kind": kind})
	if inbox.size() > 120:
		inbox.resize(120)


# ==================================================================== turns

func can_advance() -> bool:
	return active and is_formed() and not game_over and queue.is_empty()


func advance_week() -> void:
	if not can_advance():
		return
	WeekSim.run()
	changed.emit()
	autosave_if_idle()


## Autosaves once the week's events are all dealt with, rather than after
## every one (each save takes 20-80 ms late in a career).
func autosave_if_idle() -> void:
	if Settings.autosave and active and not game_over and _unsaved and queue.is_empty() and current_event.is_empty():
		save_game()


func has_unsaved_changes() -> bool:
	return _unsaved and active and is_formed() and not game_over


func has_events() -> bool:
	return not queue.is_empty()


## Takes the next event to show. It stays the current event (and in the
## save) until it is resolved or finish_event() is called. Events that no
## longer make sense (see Events.still_valid) are dropped.
func pop_event() -> Dictionary:
	current_event = {}
	_unsaved = true
	while not queue.is_empty():
		var ev: Dictionary = queue.pop_front()
		if Events.still_valid(ev):
			current_event = ev
			break
	if current_event.is_empty():
		autosave_if_idle()   # the week's events are done
	return current_event


## The event on screen has been dealt with (for events with no choice, like
## news or gig night, closing it is enough).
func finish_event() -> void:
	current_event = {}


## Resolve an event choice. Returns a result dict for the UI
## ({title, text, icon, kind}) or {} if nothing to show.
func resolve_event(ev: Dictionary, choice: Variant) -> Dictionary:
	# Done with it before resolving: the save below must not bring it back.
	current_event = {}
	if ev.is_empty():
		return {}
	var res := Events.resolve(ev, choice)
	changed.emit()
	autosave_if_idle()
	return res


func end_game(reason: String) -> void:
	game_over = true
	end_reason = reason
	_record_hall_of_fame()
	delete_save()
	changed.emit()


# ============================================================ hall of fame

func legacy_score() -> int:
	var s := float(stats.peak_fame) * 100.0
	s += sqrt(maxf(0.0, float(stats.earned))) * 4.0
	s += band_age() * 10.0
	if int(stats.best_nat) > 0:
		s += maxi(0, Charts.NAT_SIZE + 1 - int(stats.best_nat)) * 60.0
	s += int(flags.albums) * 800.0
	if end_reason == "retired":
		s *= 1.25
	return int(s)


func _record_hall_of_fame() -> void:
	var list := load_hall_of_fame()
	list.append({
		"band": band_name, "manager": manager().short if manager_id != "" else "?", "genre": Data.genre_name(genre),
		"weeks": band_age(), "peak_fame": int(stats.peak_fame), "earned": float(stats.earned),
		"best_nat": int(stats.best_nat), "albums": int(flags.albums), "ending": end_reason, "score": legacy_score(),
		"difficulty": Settings.DIFFICULTY_NAMES[clampi(difficulty, 0, 2)],
	})
	list.sort_custom(func(a, b): return int(a.score) > int(b.score))
	if list.size() > 10:
		list.resize(10)
	var f := FileAccess.open(HOF_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(list))


func load_hall_of_fame() -> Array:
	if not FileAccess.file_exists(HOF_PATH):
		return []
	var f := FileAccess.open(HOF_PATH, FileAccess.READ)
	if f == null:
		return []
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Array else []


# ================================================================ save/load

## What a new career's stats and flags start at. Loading an older save fills
## in any key it's missing with these (a missing "final_tour_start" must not
## read as "on tour since week 0").
const STAT_DEFAULTS := {"earned": 0.0, "spent": 0.0, "gigs": 0, "best_rating": 0.0, "peak_fame": 0.0, "best_nat": 0,
	"best_album": 0, "interviews": 0, "hired": 0, "best_venue": -1, "total_attendance": 0}
const FLAG_DEFAULTS := {"top20_since_album": 0, "albums": 0, "doc_done": false, "film_done": false, "final_tour_start": -1,
	"famous_weeks": 0, "last_release_week": -99, "last_producer_week": -99, "last_label_week": -99,
	"last_star_week": -99, "pending_album": {}, "final_tour_gigs": 0, "fatigue": 0.0}
const SAVE_KEYS := ["week", "manager_id", "manager_choices", "funds", "band_name", "genre", "musicians", "lineup",
	"practice_idx", "focus", "base_city", "buzz", "peak_reach", "formed_week", "demos", "demo_progress",
	"gig_offers", "gig_cities", "gig_city", "gig_booked", "gig_month", "gig_skipped", "gig_history", "releases", "chart_nat", "chart_local",
	"chart_album", "chart_records", "rivals", "trends", "inbox", "queue", "report", "stats", "flags", "last_gig_rating",
	"last_gig_week", "used_titles", "next_uid", "difficulty"]
const INT_KEYS := ["week", "practice_idx", "formed_week", "gig_booked", "gig_month", "last_gig_week", "next_uid", "difficulty",
	"base_city", "gig_city"]


func has_save() -> bool:
	for path in [SAVE_PATH, SAVE_PATH + ".bak", OLD_SAVE_PATH]:
		if FileAccess.file_exists(path):
			return true
	return false


func save_game() -> void:
	if not active or not is_formed() or game_over:
		return
	var d := {"version": SAVE_VERSION}
	for k in SAVE_KEYS:
		d[k] = get(k)
	if not current_event.is_empty():
		d.queue = [current_event] + queue
	d["public"] = public.to_dict()
	d["table_ids"] = {"gigs": Data.gigs.map(func(r): return r.id), "practice": Data.practice.map(func(r): return r.id)}
	if _write_save(d):
		_unsaved = false


## Writes to a temp file first and only then swaps it in, so a save that is
## cut short (app killed, battery, tab closed) can't replace a good one.
## The previous save is kept as a backup.
func _write_save(d: Dictionary) -> bool:
	var tmp := SAVE_PATH + ".tmp"
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(d)
	var ok := f.get_error() == OK
	f.close()
	if not ok:
		_remove_file(tmp)
		return false
	var bak := SAVE_PATH + ".bak"
	if FileAccess.file_exists(SAVE_PATH):
		_remove_file(bak)
		DirAccess.rename_absolute(_abs(SAVE_PATH), _abs(bak))
	if DirAccess.rename_absolute(_abs(tmp), _abs(SAVE_PATH)) != OK:
		return false
	_remove_file(OLD_SAVE_PATH)
	return true


## Loads the save, or its backup if the save is damaged, or an old JSON save.
func load_game() -> bool:
	for path in [SAVE_PATH, SAVE_PATH + ".bak"]:
		if _apply_save(_read_save(path)):
			return true
	return _apply_save(_read_json_save(OLD_SAVE_PATH))


func _read_save(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return null
	return f.get_var()


func _read_json_save(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _apply_save(d: Variant) -> bool:
	if not d is Dictionary or int(d.get("version", 0)) != SAVE_VERSION or not d.has("public"):
		return false
	var pub := Public.new()
	if not pub.from_dict(d.public):
		return false
	public = pub
	# Saves from before difficulty was kept with the career take the current setting.
	difficulty = Settings.difficulty
	for k in SAVE_KEYS:
		if not d.has(k):
			continue
		var v = d[k]
		if k in INT_KEYS:
			v = int(v)
		elif k == "gig_offers":
			v = (v as Array).map(func(x): return int(x))
		set(k, v)
	# Old JSON saves turned ints into floats; tidy the ones used as indices
	# or counters (binary saves keep their types, so this changes nothing).
	for id in musicians:
		var m: Dictionary = musicians[id]
		for key in ["age", "tier", "ease", "inst", "joined", "cooldown", "last_complaint", "min_fame"]:
			m[key] = int(m[key])
		m.last_fame_event = int(m.get("last_fame_event", -99))
		m.fame = float(m.get("fame", 0.0))
	for key in gig_cities.keys():
		gig_cities[key] = int(gig_cities[key])
	for r in rivals:
		if r.has("city"):
			r.city = int(r.city)
	_fill_defaults(stats, STAT_DEFAULTS)
	_fill_defaults(flags, FLAG_DEFAULTS)
	_remap_tables(d.get("table_ids", {}))
	_unsaved = false
	current_event = {}
	active = true
	game_over = false
	end_reason = ""
	changed.emit()
	return true


## Gig venues and rehearsal rooms are kept by their position in the list
## (which is also their rank). Saves record the order of ids, so if an
## update adds or removes one, saved positions are moved to the same venue.
func _remap_tables(saved: Dictionary) -> void:
	var gm := _index_map(saved.get("gigs", []), Data.gigs)
	if not gm.is_empty():
		var offers: Array = []
		for i in gig_offers:
			var n: int = gm.get(int(i), -1)
			if n >= 0 and not n in offers:
				offers.append(n)
		gig_offers = offers
		var cities := {}
		for k in gig_cities:
			cities[str(gm.get(int(k), -1))] = gig_cities[k]
		gig_cities = cities
		if gig_booked >= 0:
			gig_booked = gm.get(gig_booked, -1)
		if int(stats.best_venue) >= 0:
			stats.best_venue = gm.get(int(stats.best_venue), -1)
		for g in gig_history:
			g.venue = gm.get(int(g.venue), 0)
		for ev in queue:
			if ev.type == "gig":
				ev.gig.venue = gm.get(int(ev.gig.venue), 0)
	var pm := _index_map(saved.get("practice", []), Data.practice)
	if not pm.is_empty():
		practice_idx = pm.get(practice_idx, 0)


## Old position -> new position for a table whose order changed ({} if it
## didn't). A row that was removed maps to the nearest one below it.
func _index_map(old_ids: Array, table: Array) -> Dictionary:
	var now: Array = table.map(func(r): return r.id)
	if old_ids.is_empty() or old_ids == now:
		return {}
	var map := {}
	var last := 0
	for i in old_ids.size():
		var j := now.find(old_ids[i])
		if j >= 0:
			last = j
		map[i] = j if j >= 0 else last
	return map


## Adds any key an older save doesn't have, with its default, and turns
## numbers back into ints where the default is an int (old JSON saves).
func _fill_defaults(d: Dictionary, defaults: Dictionary) -> void:
	for key in defaults:
		var def: Variant = defaults[key]
		if not d.has(key):
			d[key] = def.duplicate(true) if def is Dictionary or def is Array else def
		elif def is int:
			d[key] = int(d[key])


func delete_save() -> void:
	for path in [SAVE_PATH, SAVE_PATH + ".bak", SAVE_PATH + ".tmp", OLD_SAVE_PATH]:
		_remove_file(path)


func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(_abs(path))


func quit_to_menu() -> void:
	if active and not game_over:
		save_game()
	active = false
