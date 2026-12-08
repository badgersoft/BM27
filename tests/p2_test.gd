extends Node
## Regression checks for the P2 fixes in TODO.md. Run:
##   godot --headless --path . res://tests/p2_test.tscn
## Any save already in user:// is moved aside first and put back at the end.

var failures := 0
var _moved: Array = []
const SAVE_FILES := [Game.SAVE_PATH, Game.SAVE_PATH + ".bak", Game.SAVE_PATH + ".tmp", Game.OLD_SAVE_PATH]


func _ready() -> void:
	Settings.set_meta("no_save", true)
	Settings.autosave = false
	Settings.confirm_next_week = false
	_stash_saves()
	await get_tree().process_frame
	_test_reproducible()
	seed(4242)
	Game.new_game()
	Game.choose_manager(Game.manager_choices[0])
	var bot := AutoPlayer.new()
	bot.setup_band(2)
	for i in 200:
		bot.play_week()
	print("        career at week %d: fame %d, %d people engaged" % [Game.week, int(Game.fame()), Game.public.engaged.size()])
	# Game logic
	_test_ids()
	_test_still_valid()
	_test_interview_backfire()
	_test_tour_estimate()
	_test_offer_cities()
	_test_promote_focus()
	_test_small_fixes()
	_test_flag_defaults()
	_test_remap()
	# Long careers
	_test_new_talent()
	_test_peak_decay()
	_test_record_trim()
	_test_difficulty()
	# Performance
	_test_top_fans()
	_test_expected_crowd()
	_test_titles_cache(bot)
	_test_autosave_policy()
	# UI
	await _test_ui()
	_restore_saves()
	print("\nP2 checks: %s" % ("all passed" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func _stash_saves() -> void:
	for p in SAVE_FILES:
		if FileAccess.file_exists(p):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(p + ".p2keep"))
			_moved.append(p)


func _restore_saves() -> void:
	Game.delete_save()
	for p in _moved:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(p + ".p2keep"), ProjectSettings.globalize_path(p))


func _state_bytes() -> PackedByteArray:
	var d := []
	for k in Game.SAVE_KEYS:
		d.append(Game.get(k))
	var p := Game.public
	d.append_array([p.fanatic, p.tier, p.fan_weeks, p.exposure, p.momentum])
	return var_to_bytes(d)


# ------------------------------------------------------------- game logic

# The same seed plays the same career.
func _test_reproducible() -> void:
	print("Runs can be reproduced")
	var runs: Array = []
	for r in 2:
		seed(99)
		Game.new_game()
		Game.choose_manager(Game.manager_choices[0])
		var bot := AutoPlayer.new()
		bot.setup_band(2)
		for i in 80:
			bot.play_week()
		runs.append(_state_bytes())
	_check(runs[0] == runs[1], "two careers from the same seed are identical after 80 weeks")


func _test_ids() -> void:
	print("Saved events refer to data by id")
	var bad: Array = []
	for pair in [["OUTLETS", MediaData.OUTLETS], ["PRODUCERS", MediaData.PRODUCERS], ["LABELS", MediaData.LABELS],
			["RANDOM_EVENTS", MediaData.RANDOM_EVENTS], ["FAME_EVENTS", MediaData.FAME_EVENTS]]:
		var seen := {}
		for row in pair[1]:
			if not row.has("id") or seen.has(row.id):
				bad.append(pair[0])
				break
			seen[row.id] = true
	_check(bad.is_empty(), "every outlet, producer, label and event has a unique id %s" % ("" if bad.is_empty() else str(bad)))
	var o: Dictionary = MediaData.OUTLETS[3]
	_check(MediaData.find(MediaData.OUTLETS, o.id) == o and MediaData.find(MediaData.OUTLETS, 3) == o, "rows are found by id, and by position for old saves")
	_check(MediaData.find(MediaData.OUTLETS, "no_such_outlet").is_empty() and MediaData.find(MediaData.OUTLETS, 999).is_empty(), "an unknown id or position finds nothing")
	var scopes := {}
	for row in MediaData.OUTLETS:
		scopes[row.scope] = true
	_check(scopes.keys().all(func(s): return s in ["local", "region", "reach"]), "every outlet says how far it reaches %s" % str(scopes.keys()))


func _test_still_valid() -> void:
	print("Events that no longer make sense are dropped")
	var mems := Game.members()
	var ex: Dictionary = {}
	for id in Game.musicians:
		if Game.musicians[id].status != "band":
			ex = Game.musicians[id]
			break
	Game.queue.clear()
	Game.finish_event()
	Game.queue.append({"type": "interview", "outlet": "no_such_outlet"})
	Game.queue.append({"type": "fame", "id": MediaData.FAME_EVENTS[0].id, "mid": ex.id})
	Game.queue.append({"type": "news", "story": 0})
	var ev := Game.pop_event()
	_check(ev.get("type", "") == "news", "an interview with a removed outlet and a fame event about an ex-member are skipped")
	Game.finish_event()
	var rnd := {"type": "random", "id": MediaData.RANDOM_EVENTS[0].id, "mid": ex.id}
	_check(Events.still_valid(rnd) and Game.musicians[rnd.mid].status == "band", "a random event about an ex-member goes to someone still in the band")
	var prod := {"type": "producer", "options": [MediaData.PRODUCERS[0].id, "no_such_producer"]}
	_check(Events.still_valid(prod) and prod.options == [MediaData.PRODUCERS[0].id], "a removed producer is taken off the list")
	_check(not mems.is_empty(), "the band has members to test with")
	Game.queue.clear()


func _test_interview_backfire() -> void:
	print("Interview results show the listeners lost")
	var o: Dictionary = MediaData.OUTLETS[MediaData.OUTLETS.size() - 1]
	var shown := ""
	for attempt in 40:
		var l0 := Game.listeners
		var res: Dictionary = Events.resolve({"type": "interview", "outlet": o.id}, "wild")
		if res.get("kind", "") == "bad":
			shown = str(res.text).get_slice("Listeners ", 1).get_slice(".", 0)
			_check(Game.listeners < l0 and shown.begins_with("−"), "a backfire shows the listeners lost (Listeners %s)" % shown)
			break
	if shown == "":
		_check(false, "a wild interview backfired in 40 tries")


func _test_tour_estimate() -> void:
	print("Gig estimates on the Final Tour")
	var c := Game.base_city
	var base := WeekSim.walk_in_base(500, c, false)
	_check(absf(WeekSim.walk_in_base(500, c, true) - base * 1.5) < 0.01, "tour walk-ins are 1.5x, as at the gig")
	var big := Data.gigs.size() - 1
	var start := int(Game.flags.final_tour_start)
	Game.flags.final_tour_start = -1
	var off := Game.estimate_attendance(big)
	Game.flags.final_tour_start = Game.week
	var on := Game.estimate_attendance(big)
	Game.flags.final_tour_start = start
	_check(on.x > off.x, "the estimate on tour is higher (%d-%d, against %d-%d)" % [on.x, on.y, off.x, off.y])


func _test_offer_cities() -> void:
	print("Gig offers away from home")
	var bad := 0
	var away := 0
	var home := 0
	for idx in Data.gigs.size():
		var v: Dictionary = Data.gigs[idx]
		if float(v.draw) <= 0.0 or RegionData.VENUE_CITY.has(v.id):
			continue
		for k in 20:
			var city := WeekSim._place_offer(idx, {})
			if city == Game.base_city:
				home += 1
				continue
			away += 1
			if Game.expected_crowd(idx, city) < float(v.draw):
				bad += 1
	_check(bad == 0 and away > 0, "every offer placed away from home is in a city whose crowd would fill it (%d away, %d at home)" % [away, home])


func _test_promote_focus() -> void:
	print("Promote you can't afford")
	Game.queue.clear()
	Game.focus = "promote"
	var funds := Game.funds
	Game.funds = Game.promote_cost() * 0.5
	Game.advance_week()
	_check(Game.focus == "promote", "the focus is still Promote the week after (now %s)" % Game.focus)
	Game.funds = maxf(Game.funds, funds)
	Game.focus = "rehearse"
	Game.queue.clear()
	Game.finish_event()


func _test_small_fixes() -> void:
	print("Small fixes")
	var best := int(Game.stats.best_nat)
	var reason := Game.end_reason
	Game.end_reason = ""
	Game.stats.best_nat = 1
	var top := Game.legacy_score()
	Game.stats.best_nat = Charts.NAT_SIZE
	var bottom := Game.legacy_score()
	Game.stats.best_nat = best
	Game.end_reason = reason
	_check(top - bottom == (Charts.NAT_SIZE - 1) * 60, "a No.1 scores %d more than a No.%d (the chart is a Top %d)" % [top - bottom, Charts.NAT_SIZE, Charts.NAT_SIZE])
	_check([U.ordinal(1), U.ordinal(2), U.ordinal(3), U.ordinal(11), U.ordinal(22), U.ordinal(13)] == ["1st", "2nd", "3rd", "11th", "22nd", "13th"], "ordinals: 1st 2nd 3rd 11th 22nd 13th")
	var src := FileAccess.get_file_as_string("res://scripts/data/media_data.gd")
	_check(src.contains("{nth}") and not src.contains("{n}th"), "stories use {nth}, not a hard-coded \"th\"")
	var p := Game.public
	p._ensure()
	var fans: int = p.tier.count(Public.FAN)
	p.drop_fans(3)
	p._ensure()
	_check(p.tier.count(Public.FAN) == fans - 3, "drop_fans(3) turns exactly three fans back into listeners")


func _test_flag_defaults() -> void:
	print("Missing keys load with the right defaults")
	Game.queue.clear()
	Game.finish_event()
	var saved_flags := Game.flags.duplicate(true)
	for k in ["final_tour_start", "last_label_week", "albums"]:
		Game.flags.erase(k)
	Game.save_game()
	Game.load_game()
	_check(int(Game.flags.final_tour_start) == -1 and not Game.is_final_tour(), "a missing final_tour_start means not on tour")
	_check(int(Game.flags.get("last_label_week", 0)) == -99, "a missing last_*_week is long ago (-99)")
	Game.flags = saved_flags


func _test_remap() -> void:
	print("Saves follow venues that moved")
	var ids: Array = Data.gigs.map(func(r): return r.id)
	var n := ids.size()
	var keep := [Game.gig_offers.duplicate(), Game.gig_cities.duplicate(), Game.gig_booked, int(Game.stats.best_venue), Game.practice_idx]
	# A save written when the venue list ran the other way round.
	var old: Array = ids.duplicate()
	old.reverse()
	Game.gig_offers = [0, 1]
	Game.gig_cities = {"0": 3, "1": 4}
	Game.gig_booked = 1
	Game.stats.best_venue = 2
	Game._remap_tables({"gigs": old})
	_check(Game.gig_offers == [n - 1, n - 2] and Game.gig_booked == n - 2 and int(Game.stats.best_venue) == n - 3 \
		and Game.gig_cities.get(str(n - 1), -1) == 3, "offers, the booking and the best venue point at the same venues")
	# A venue that has since been removed falls back to the one before it.
	var gone: Array = ids.duplicate()
	gone.insert(2, "a_venue_since_removed")
	Game.gig_offers = [2, 3]
	Game.gig_booked = -1
	Game._remap_tables({"gigs": gone})
	_check(Game.gig_offers == [1, 2], "a removed venue maps to the one below it (%s)" % str(Game.gig_offers))
	Game.gig_offers = keep[0]
	Game.gig_cities = keep[1]
	Game.gig_booked = keep[2]
	Game.stats.best_venue = keep[3]
	Game.practice_idx = keep[4]


# ----------------------------------------------------------- long careers

func _free(role: String) -> Array:
	return Game.musicians.values().filter(func(m): return m.role == role and m.status == "free")


func _test_new_talent() -> void:
	print("New talent every year")
	var before := Game.musicians.size()
	var young := Game.musicians.values().filter(func(m): return int(m.age) <= 21).size()
	var rep := {"lines": []}
	WeekSim._new_year(rep)
	var young_after := Game.musicians.values().filter(func(m): return int(m.age) <= 21).size()
	_check(young_after - young >= 16, "16+ young hopefuls arrive (%d)" % (young_after - young))
	var over := InstrumentData.ROLES.filter(func(r): return _free(r).filter(func(m): return int(m.tier) == 0).size() > WeekSim.FREE_AGENTS_PER_ROLE)
	_check(over.is_empty(), "no role has more than %d free agents" % WeekSim.FREE_AGENTS_PER_ROLE)
	_check(rep.lines.any(func(l): return str(l.text).begins_with("New faces")), "the report says so (%d musicians, was %d)" % [Game.musicians.size(), before])
	var levels := Game.rivals.filter(func(r): return bool(r.local)).map(func(r): return float(r.level))
	_check(not levels.is_empty() and levels.all(func(l): return l >= 2.0 and l <= 44.0), "local rivals have a level to drift towards, 2-44")


func _test_peak_decay() -> void:
	print("The peak fades")
	var wk := Game.week
	while U.date(Game.week).week_of_month != 1:
		Game.week += 1
	var peak := Game.peak_reach
	Game.peak_reach = Game.reach() * 10.0 + 1000.0
	var high := Game.peak_reach
	WeekSim._track_peaks()
	_check(absf(Game.peak_reach - high * 0.99) < 0.01, "an old peak loses 1% a month")
	Game.peak_reach = peak
	Game.week = wk


func _test_record_trim() -> void:
	print("The record books stay small")
	var book := {}
	for i in 90:
		book["t%d|a" % i] = {"title": "t%d" % i, "artist": "a", "weeks": 1 + i % 7, "first": i, "player": i % 30 == 5}
	Charts._trim_book(book, "t89|a")
	var players := book.values().filter(func(r): return r.player).size()
	_check(book.size() <= Charts.RECORDS_KEPT + 4 and players == 3 and book.has("t89|a"), "trimmed to %d entries, keeping the player's 3 and the current No.1" % book.size())


func _test_difficulty() -> void:
	print("Difficulty belongs to the career")
	var keep_game := Game.difficulty
	var keep_set := Settings.difficulty
	Game.difficulty = 2
	Settings.difficulty = 0
	_check(Settings.level() == 2, "changing the setting mid-career doesn't change this career")
	Game.queue.clear()
	Game.finish_event()
	Game.save_game()
	Game.difficulty = 1
	Game.load_game()
	_check(Game.difficulty == 2, "the career's difficulty is saved")
	Game.difficulty = keep_game
	Settings.difficulty = keep_set


# ------------------------------------------------------------ performance

func _test_top_fans() -> void:
	print("Top fans")
	var p := Game.public
	p._ensure()
	var idx: Array = []
	for i in p.engaged:
		if int(p.tier[i]) >= Public.FAN:
			idx.append(i)
	idx.sort_custom(func(a, b): return p.fanatic[a] > p.fanatic[b] or (p.fanatic[a] == p.fanatic[b] and p.fan_weeks[a] > p.fan_weeks[b]))
	var want: Array = idx.slice(0, 25).map(func(i): return p.person(i))
	_check(p.top_fans(25) == want, "the one-pass top 25 matches a full sort (%d fans)" % idx.size())


func _test_expected_crowd() -> void:
	print("Expected crowds")
	var p := Game.public
	var worst := 0.0
	for vc in p.cities.size():
		var area: Array = p.home_area(vc)
		for tour in [false, true]:
			var travel := 1.2
			var want := 0.0
			for i in p.engaged:
				var t := int(p.tier[i])
				var q: float = p.ATTEND[t]
				if tour and t <= Public.REGULAR:
					q *= 2.5
				var pc := int(p.city[i])
				if pc != vc:
					q *= minf(1.0, (p.TRAVEL_REGION[t] if pc in area else p.TRAVEL_FAR[t]) * travel)
				want += minf(0.98, q * (0.4 + p.gig[i] * 0.009))
			var got: Array = p.gig_crowd(vc, travel, tour, true).counts
			var total := 0.0
			for c in got:
				total += c
			worst = maxf(worst, absf(total - want) / maxf(1.0, want))
	_check(worst < 1e-6, "match a person-by-person sum in every city")
	var t := Time.get_ticks_usec()
	p._dirty = true
	p.gig_crowd(Game.base_city, 1.0, false, true)
	p.gig_crowd(Game.base_city, 0.5, false, true)
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	print("        two venues' expected crowds after a change: %.1f ms" % ms)


func _test_titles_cache(bot: AutoPlayer) -> void:
	print("Chart titles")
	bot.play_week()
	_check(Charts._titles_cache == null, "the titles set is only kept during a chart update")
	var used := Charts.titles_in_use()
	_check(Game.chart_nat.all(func(e): return used.has(str(e.title).to_lower())), "every title in the chart counts as used")


func _test_autosave_policy() -> void:
	print("Saving less often")
	Settings.autosave = true
	Game.queue.clear()
	Game.finish_event()
	Game.delete_save()
	for i in 3:
		Game.queue.append({"type": "news", "story": i})
	Game.pop_event()
	Game.finish_event()
	Game.pop_event()
	Game.resolve_event(Game.current_event, "ok")
	_check(not Game.has_save(), "nothing is saved while the week's events are still showing")
	Game.pop_event()
	Game.finish_event()
	Game.pop_event()
	_check(Game.has_save() and not Game.has_unsaved_changes(), "the game saves once the queue is empty")
	Settings.autosave = false


# --------------------------------------------------------------------- UI

func _test_ui() -> void:
	print("UI")
	var main: Control = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	Game.queue.clear()
	Game.finish_event()
	main.show_screen("hq")
	await get_tree().process_frame
	main.close_all_modals()
	# Modals close by their content, once.
	var a := UI.vbox()
	var b := UI.vbox()
	main.open_modal(a)
	main.open_modal(b)
	_check(main.close_modal(a) and main.has_modal() and main.is_modal_open(b), "closing the lower modal leaves the top one open")
	_check(not main.close_modal(a), "closing it again does nothing")
	main.close_all_modals()
	# A double tap on an event choice only resolves it once.
	var v := UI.vbox()
	main.open_modal(v)
	var n := int(Game.stats.interviews)
	var ev := {"type": "interview", "outlet": MediaData.OUTLETS[0].id}
	EventView._choose(main, v, ev, "humble", func(): pass)
	EventView._choose(main, v, ev, "humble", func(): pass)
	_check(int(Game.stats.interviews) == n + 1, "a double tap answers an interview once")
	main.close_all_modals()
	# Only a left click on the dim closes a modal.
	var w: Control = main.open_modal(UI.vbox(), 400, true)
	var dim: Control = w.get_child(0)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	dim.gui_input.emit(right)
	var wheel := right.duplicate()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	dim.gui_input.emit(wheel)
	_check(main.is_modal_open(w), "a right click or the wheel on the dim leaves it open")
	var left := right.duplicate()
	left.button_index = MOUSE_BUTTON_LEFT
	dim.gui_input.emit(left)
	_check(not main.is_modal_open(w) and not w.visible, "a left click closes it, hidden at once")
	main.close_all_modals()
	# Tooltips that used to be ignored.
	var m := UI.meter(0.5, UITheme.GOLD)
	m.tooltip_text = "x"
	var plain := UI.meter(0.5, UITheme.GOLD)
	main.add_child(m)
	main.add_child(plain)
	var tl := UI.tip(UI.label("y"), "z")
	_check(m.mouse_filter != Control.MOUSE_FILTER_IGNORE and plain.mouse_filter == Control.MOUSE_FILTER_IGNORE \
		and tl.mouse_filter != Control.MOUSE_FILTER_IGNORE, "meters and labels with a tooltip take the mouse; plain ones don't")
	m.queue_free()
	plain.queue_free()
	# Labels sized from their real font.
	var bio := UI.fixed_lines(UI.label("x", "BodyMuted", null, true), 2)
	bio.add_theme_font_size_override("font_size", 40)
	main.add_child(bio)
	_check(bio.custom_minimum_size.y > 80.0, "a two-line label is measured with its own font (%d px)" % int(bio.custom_minimum_size.y))
	bio.queue_free()
	var hq: Control = main.current
	# Member cards fit two to a row on a phone at XL (1104 px for the page).
	var insts := {}
	for mem in Game.members():
		insts[mem.id] = mem.inst
		mem.inst = 0   # every card shows "Wants better"
	hq.open_page("band")
	await get_tree().process_frame
	var card_w: Array = []
	for grid in _find(hq.page, func(c): return c is GridContainer):
		for card in grid.get_children():
			card_w.append(int(card.get_combined_minimum_size().x))
	for mem in Game.members():
		mem.inst = insts[mem.id]
	_check(not card_w.is_empty() and card_w.max() <= (1104 - 48 - 16) / 2, "member cards fit two to a row on a phone (widest %d px of %d)" % [card_w.max() if not card_w.is_empty() else -1, (1104 - 48 - 16) / 2])
	# Empty Inbox.
	var inbox := Game.inbox
	Game.inbox = []
	hq.open_page("inbox")
	await get_tree().process_frame
	var cards := _find(hq.page, func(c): return c is PanelContainer)
	_check(cards.is_empty(), "an empty Inbox has no empty card")
	Game.inbox = inbox
	# A tap on something with a tooltip shows it on a touch screen.
	hq.open_page("home")
	await get_tree().process_frame
	var tipped := UI.tip(UI.label("TAP ME", "H2"), "This is a tooltip")
	tipped.position = Vector2(400, 300)
	tipped.size = Vector2(200, 60)
	main.add_child(tipped)
	await get_tree().process_frame
	var toasts: int = main.toast_box.get_child_count()
	var at := tipped.get_global_rect().get_center()
	for pressed in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = pressed
		main._input(t)
		await get_tree().process_frame
	await get_tree().process_frame
	_check(main.toast_box.get_child_count() > toasts, "a tap shows the tooltip as a toast")
	tipped.queue_free()
	# Gift buttons now say what they do; they still fit the treat dialog.
	var rich_funds := Game.funds
	Game.funds = 1.0e9   # every gift on offer
	var opts: Control = load("res://scripts/pages/band_page.gd").treat_options(main, Game.members()[0].id, func(_c): pass)
	main.add_child(opts)
	await get_tree().process_frame
	var need := opts.get_combined_minimum_size().x
	_check(need <= 660.0 - 56.0, "the treat options fit the dialog (%d of %d px)" % [int(need), 660 - 56])
	opts.queue_free()
	Game.funds = rich_funds
	# Resizing rebuilds the layout.
	main._on_resized()
	await get_tree().process_frame
	_check(is_instance_valid(main.current) and main.current.page != null, "a resize rebuilds the HQ")
	main.close_all_modals()
	main.queue_free()


func _find(root: Node, pred: Callable) -> Array:
	var out: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if pred.call(n):
			out.append(n)
		stack.append_array(n.get_children())
	return out
