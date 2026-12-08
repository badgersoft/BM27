extends Node
## Soak test: plays many complete careers with varied managers, cities,
## difficulty and play styles, checking invariants every week and doing a
## save/load round trip (then playing on from the loaded state) every 50 weeks.
## Run:
##   godot --headless --path . res://tests/soak_test.tscn -- --careers=8 --weeks=600 --seed=1
##   --style=bot|lazy|chaos|mixed (default mixed)   --autosave (keep weekly autosaves on)
## Prints one line per problem ("ISSUE ...") and a summary per career.

var careers := 6
var weeks := 600
var base_seed := 1
var style_arg := "mixed"
var keep_autosave := false
var issues: Dictionary = {}   # text -> count
var bot := AutoPlayer.new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--careers="):
			careers = int(a.get_slice("=", 1))
		elif a.begins_with("--weeks="):
			weeks = int(a.get_slice("=", 1))
		elif a.begins_with("--seed="):
			base_seed = int(a.get_slice("=", 1))
		elif a.begins_with("--style="):
			style_arg = a.get_slice("=", 1)
		elif a == "--autosave":
			keep_autosave = true
	Settings.set_meta("no_save", true)
	Settings.autosave = keep_autosave
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	for c in careers:
		_career(c)
	print("\n==== SOAK SUMMARY (%d careers, %.1fs) ====" % [careers, (Time.get_ticks_msec() - t0) / 1000.0])
	if issues.is_empty():
		print("No issues.")
	for k in issues:
		print("ISSUE x%d: %s" % [issues[k], k])
	get_tree().quit(0)


func _issue(text: String) -> void:
	if not issues.has(text):
		print("ISSUE wk%d: %s" % [Game.week, text])
	issues[text] = int(issues.get(text, 0)) + 1


func _career(c: int) -> void:
	var seed_v := base_seed * 1000 + c
	seed(seed_v)
	var styles := ["bot", "lazy", "chaos"]
	var style: String = style_arg if style_arg != "mixed" else styles[c % styles.size()]
	Settings.difficulty = c % 3
	Game.new_game()
	Game.choose_manager(Game.manager_choices[randi() % Game.manager_choices.size()])
	bot.neglect = style == "lazy"
	bot.setup_band(randi() % Game.public.cities.size())
	var mem0 := OS.get_static_memory_usage()
	var slowest := 0.0
	var total_ms := 0.0
	var save_ms := 0.0
	var save_kb := 0.0
	var seen: Dictionary = {}
	var played := 0
	for i in weeks:
		if Game.game_over:
			break
		var t := Time.get_ticks_usec()
		if style == "chaos":
			_chaos_week(seen)
		else:
			bot.play_week(seen)
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		total_ms += ms
		slowest = maxf(slowest, ms)
		played += 1
		_check()
		if Game.week % 50 == 0 and not Game.game_over:
			var r := _round_trip()
			save_ms = maxf(save_ms, r.x)
			save_kb = maxf(save_kb, r.y)
	var mem1 := OS.get_static_memory_usage()
	print("career %d [%s, %s, diff %d, %s]: %d weeks, fame %.0f, fans %s, funds %s, releases %d, end=%s | week avg %.1fms max %.0fms | save %.0fms %.0fKB | mem +%.1fMB | events %s" % [
		c, style, Game.manager().short, Settings.difficulty, Game.city_name(), played, Game.fame(), U.num(Game.true_fans),
		U.money(Game.funds), Game.releases.size(), Game.end_reason if Game.game_over else "running",
		total_ms / maxf(1.0, played), slowest, save_ms, save_kb, (mem1 - mem0) / 1048576.0, seen])
	print("   sizes: inbox %d, gig_history %d, releases %d, used_titles %d, recent_titles %d, records %d/%d, chart_nat %d, chart_local %d, chart_album %d, demos %d, event_seen %d, news_recent %d" % [
		Game.inbox.size(), Game.gig_history.size(), Game.releases.size(), Game.used_titles.size(),
		(Game.flags.get("recent_titles", []) as Array).size(), (Game.chart_records.get("single", {}) as Dictionary).size(),
		(Game.chart_records.get("album", {}) as Dictionary).size(), Game.chart_nat.size(), Game.chart_local.size(),
		Game.chart_album.size(), Game.demos.size(), (Game.flags.get("event_seen", {}) as Dictionary).size(),
		(Game.flags.get("news_recent", []) as Array).size()])


# ------------------------------------------------------------- invariants

func _bad(x: float) -> bool:
	return is_nan(x) or is_inf(x)


func _check() -> void:
	if _bad(Game.funds) or Game.funds < -0.5:
		_issue("funds invalid (%s)" % str(Game.funds))
	var f := Game.fame()
	if _bad(f) or f < 0.0 or f > 100.001:
		_issue("fame out of range (%s)" % str(f))
	if _bad(Game.true_fans) or Game.true_fans < 0 or _bad(Game.listeners) or Game.listeners < 0:
		_issue("fans/listeners invalid")
	for m in Game.members():
		for k in ["happy", "skill", "pot", "fame"]:
			var v := float(m.get(k, 0.0))
			if _bad(v) or v < -0.001 or v > 100.001:
				_issue("member %s out of range" % k)
	if Game.is_formed() and Game.members().is_empty():
		_issue("formed band has no members")
	if Game.queue.size() > 25:
		_issue("event queue large (%d)" % Game.queue.size())
	if Game.gig_history.size() > 60:
		_issue("gig_history over cap")
	for c in [Game.chart_nat, Game.chart_local, Game.chart_album]:
		if c.size() > 200:
			_issue("chart pool grew past 200")
		var seen := {}
		for e in c:
			var k := str(e.title).to_lower()
			if seen.has(k) and seen[k] != e.artist:
				_issue("duplicate chart title across artists")
			seen[k] = e.artist
			if _bad(float(e.power)):
				_issue("chart power NaN")
	if Game.week % 25 == 0:
		var p := Game.public
		var counts := [0, 0, 0, 0, 0]
		for i in p.size():
			var fv: float = p.fanatic[i]
			if _bad(fv) or fv < 0.0 or fv > 100.0:
				_issue("public fanatic out of range")
				break
			counts[p.tier[i]] += 1
		for t in 5:
			if counts[t] != p.count(t):
				_issue("public tier counts stale (tier %d: %d vs %d)" % [t, counts[t], p.count(t)])
	for r in Game.releases:
		if int(r.nat_pos) < 0 or int(r.local_pos) < 0 or _bad(float(r.revenue)):
			_issue("release stats invalid")


## Save, load, compare a fingerprint, and carry on from the loaded state.
func _round_trip() -> Vector2:
	var before := _fingerprint()
	var t := Time.get_ticks_usec()
	Game.save_game()
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	var kb := 0.0
	var fa := FileAccess.open(Game.SAVE_PATH, FileAccess.READ)
	if fa:
		kb = fa.get_length() / 1024.0
	if not Game.load_game():
		_issue("load_game failed")
		return Vector2(ms, kb)
	var after := _fingerprint()
	for k in before:
		if str(before[k]) != str(after[k]):
			_issue("save/load mismatch: %s" % k)
			print("   before: ", before[k], "\n   after:  ", after[k])
	return Vector2(ms, kb)


func _fingerprint() -> Dictionary:
	var mem := []
	for m in Game.members():
		mem.append("%s:%.2f:%.2f:%d" % [m.name, float(m.happy), float(m.skill), int(m.inst)])
	return {
		"week": Game.week, "funds": "%.2f" % Game.funds, "fame": "%.3f" % Game.fame(), "fans": "%.1f" % Game.true_fans,
		"listeners": "%.1f" % Game.listeners, "members": mem, "releases": Game.releases.size(),
		"nat_top": Game.chart_nat.slice(0, 3).map(func(e): return e.title), "stage": Game.public.stage,
		"demos": Game.demos.size(), "practice": Game.practice_idx, "queue": Game.queue.size(),
		"booked": Game.gig_booked, "offers": Game.gig_offers, "tiers": [Game.public.count(1), Game.public.count(3), Game.public.count(4)],
	}


# ------------------------------------------------------------ chaos style

## A careless manager: random focus, random gigs, random answers, random
## treats, sackings and genre switches.
func _chaos_week(seen: Dictionary) -> void:
	Game.set_focus(WeekSim.FOCUS_ORDER.pick_random())
	if Game.gig_booked < 0 and not Game.gig_offers.is_empty():
		if randf() < 0.15:
			Game.skip_gig_month()
		else:
			Game.book_gig(Game.gig_offers.pick_random())
	var r := randf()
	if r < 0.03:
		Game.treat_band(randi() % InstrumentData.BAND_TREATS.size())
	elif r < 0.05 and not Game.members().is_empty():
		Game.give_gift(Game.members().pick_random().id, randi() % 4)
	elif r < 0.06 and Game.members().size() == 4:
		Game.sack(Game.ROLES.pick_random())
	elif r < 0.065 and Game.band_age() > 40:
		Game.change_genre(Data.genres.pick_random().id)
	elif r < 0.09:
		Game.set_practice(randi() % Data.practice.size())
	elif r < 0.11 and not Game.members().is_empty():
		var m: Dictionary = Game.members().pick_random()
		Game.upgrade_instrument(m.role, mini(7, int(m.inst) + 1 + randi() % 2))
	# Fill an empty seat, as a player would.
	for role in Game.ROLES:
		if Game.member(role).is_empty():
			var mk: Array = Game.market(role)
			for m2 in mk:
				if Game.value_of(m2) <= Game.funds:
					Game.sign_musician(m2.id, Game.value_of(m2))
					break
	if Game.can_start_final_tour() and randf() < 0.01:
		Game.start_final_tour()
	if not Game.band_complete():
		return  # can't advance meaningfully; real players get a warning
	Game.advance_week()
	var guard := 0
	while Game.has_events() and guard < 50:
		guard += 1
		var ev: Dictionary = Game.pop_event()
		if ev.is_empty():
			break
		seen[ev.type] = int(seen.get(ev.type, 0)) + 1
		_chaos_event(ev)
	if guard >= 50:
		_issue("event loop did not drain")


func _chaos_event(ev: Dictionary) -> void:
	match ev.type:
		"interview":
			Game.resolve_event(ev, ["humble", "cocky", "mystery", "wild", "decline"].pick_random())
		"producer":
			Game.resolve_event(ev, ev.options.pick_random() if randf() < 0.8 else -1)
		"name_release":
			ev.feel = randi() % 5
			Game.resolve_event(ev, ev.options.pick_random() if randf() < 0.8 else U.title_case("my own %d song" % randi()))
		"label", "doc", "film", "star":
			Game.resolve_event(ev, "accept" if randf() < 0.6 else "decline")
		"complaint":
			var m: Dictionary = Game.musicians.get(ev.mid, {})
			var kinds := ["talk", "ignore", "gift", "bonus", "release"]
			var k: String = kinds.pick_random()
			var choice := {"kind": k}
			if k == "gift":
				choice.idx = randi() % 4
			elif k == "bonus" and not m.is_empty():
				var o: Array = Game.bonus_options(m)[randi() % 3]
				choice.amount = o[0]
				choice.boost = o[1]
			Game.resolve_event(ev, choice)
		"left":
			Game.resolve_event(ev, ev.options.pick_random() if not ev.options.is_empty() and randf() < 0.7 else "none")
		"random", "fame":
			var e: Dictionary = Events.event_def(ev)
			Game.resolve_event(ev, randi() % e.choices.size())
		"breakup":
			Game.resolve_event(ev, "beg" if randf() < 0.7 else "split")
		_:
			Game.resolve_event(ev, "ok")
