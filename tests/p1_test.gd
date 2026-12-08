extends Node
## Regression checks for the P1 fixes in TODO.md. Run:
##   godot --headless --path . res://tests/p1_test.tscn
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
	seed(4242)
	Game.new_game()
	Game.choose_manager(Game.manager_choices[0])
	var bot := AutoPlayer.new()
	bot.setup_band(2)
	for i in 150:
		bot.play_week()
	_test_event_on_screen_is_saved()
	_test_save_is_exact()
	_test_backup_and_old_saves()
	_test_chart_reentry(bot)
	_test_beg_costs_money()
	_test_symbol_fonts()
	await _test_ui()
	_restore_saves()
	print("\nP1 checks: %s" % ("all passed" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		failures += 1


func _stash_saves() -> void:
	for p in SAVE_FILES:
		if FileAccess.file_exists(p):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(p + ".p1keep"))
			_moved.append(p)


func _restore_saves() -> void:
	Game.delete_save()
	for p in _moved:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(p + ".p1keep"), ProjectSettings.globalize_path(p))


# P1-1: the event on screen is saved and comes back after a load.
func _test_event_on_screen_is_saved() -> void:
	print("P1-1 event on screen")
	while Game.has_events():
		Game.resolve_event(Game.pop_event(), "ok")
	Game.queue.append({"type": "breakup"})
	Game.queue.append({"type": "news", "story": 0})
	Game.pop_event()
	Game.save_game()
	Game.load_game()
	_check(Game.queue.size() == 2 and Game.queue[0].type == "breakup", "a popped, unanswered event is back at the front after a load")
	Game.funds = 1000000.0
	Game.resolve_event(Game.pop_event(), "beg")
	Game.save_game()
	Game.load_game()
	var types: Array = Game.queue.map(func(e): return e.type)
	_check(not "breakup" in types, "a resolved event does not come back after a load (queue: %s)" % str(types))
	Game.queue.clear()   # may hold the "end" of a failed plea; never resolve that here
	Game.pop_event()
	_check(Game.current_event.is_empty(), "popping an empty queue leaves no current event")


# P1-2: every saved value comes back exactly.
func _test_save_is_exact() -> void:
	print("P1-2 exact saves")
	var before := {}
	for k in Game.SAVE_KEYS:
		before[k] = var_to_bytes(Game.get(k))
	var pub_before := var_to_bytes([Game.public.fanatic, Game.public.tier, Game.public.fan_weeks, Game.public.exposure, Game.public.momentum])
	var t := Time.get_ticks_usec()
	Game.save_game()
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	var kb := FileAccess.open(Game.SAVE_PATH, FileAccess.READ).get_length() / 1024.0
	_check(Game.load_game(), "the binary save loads")
	var changed: Array = []
	for k in Game.SAVE_KEYS:
		if var_to_bytes(Game.get(k)) != before[k]:
			changed.append(k)
	_check(changed.is_empty(), "every saved key is identical after a load %s" % ("" if changed.is_empty() else str(changed)))
	var pub_after := var_to_bytes([Game.public.fanatic, Game.public.tier, Game.public.fan_weeks, Game.public.exposure, Game.public.momentum])
	_check(pub_after == pub_before, "the public is identical after a load")
	print("        save %.1f ms, %.0f KB" % [ms, kb])


# P1-3: a damaged save falls back to the backup; old JSON saves still load.
func _test_backup_and_old_saves() -> void:
	print("P1-3 backup and old saves")
	Game.save_game()
	var week_a := Game.week
	Game.week += 1
	Game.save_game()
	_check(FileAccess.file_exists(Game.SAVE_PATH + ".bak"), "the previous save is kept as a backup")
	_check(not FileAccess.file_exists(Game.SAVE_PATH + ".tmp"), "no temp file is left behind")
	var f := FileAccess.open(Game.SAVE_PATH, FileAccess.WRITE)
	f.store_string("half a save, then the battery died")
	f.close()
	_check(Game.load_game() and Game.week == week_a, "a damaged save loads the backup instead (week %d)" % Game.week)
	# An old JSON save, as written by v0.12.1 and earlier.
	var d := {"version": Game.SAVE_VERSION}
	for k in Game.SAVE_KEYS:
		d[k] = Game.get(k)
	d["public"] = Game.public.to_dict()
	var funds := Game.funds
	Game.delete_save()
	var jf := FileAccess.open(Game.OLD_SAVE_PATH, FileAccess.WRITE)
	jf.store_string(JSON.stringify(d))
	jf.close()
	_check(Game.has_save(), "an old JSON save counts as a save")
	_check(Game.load_game() and absf(Game.funds - funds) < 0.01 and Game.week == week_a, "an old JSON save loads")
	Game.save_game()
	_check(FileAccess.file_exists(Game.SAVE_PATH) and not FileAccess.file_exists(Game.OLD_SAVE_PATH), "the next save replaces the JSON file")
	Game.delete_save()
	_check(not Game.has_save(), "delete_save removes every save file")


# P1-4: a release that climbs back into a chart is charting again.
func _test_chart_reentry(bot: AutoPlayer) -> void:
	print("P1-4 chart re-entry")
	var guard := 0
	while Game.releases.filter(func(r): return r.kind == "single").is_empty() and guard < 300:
		bot.play_week()
		guard += 1
	var singles: Array = Game.releases.filter(func(r): return r.kind == "single")
	if singles.is_empty():
		_check(false, "the bot released a single to test with")
		return
	var rel: Dictionary = singles[0]
	for status in ["out", "gone"]:
		rel.status = status
		rel.out_week = Game.week - 1
		Game.chart_nat = Game.chart_nat.filter(func(e): return e.rel != rel.id)
		var e: Dictionary = Game.chart_nat[0].duplicate()
		e.player = true
		e.rel = rel.id
		e.title = rel.title
		e.pos = 7
		Game.chart_nat.insert(6, e)
		var earned := float(rel.revenue)
		Charts._update_player_releases(true, {"lines": []})
		_check(rel.status == "charting" and float(rel.revenue) > earned, "a '%s' single back at No.7 is charting and earning again" % status)
	rel.status = "out"
	rel.out_week = Game.week - 1
	Game.chart_nat = Game.chart_nat.filter(func(e): return e.rel != rel.id)
	Game.chart_local = Game.chart_local.filter(func(e): return e.rel != rel.id)
	Charts._update_player_releases(true, {"lines": []})
	_check(rel.status == "gone", "a single that stays out of the charts is retired")


# P1-5: begging the band to stay costs money, and fails without it.
func _test_beg_costs_money() -> void:
	print("P1-5 begging costs money")
	Game.funds = 50.0
	Game.queue.clear()
	Game.resolve_event({"type": "breakup"}, "beg")
	_check(not Game.queue.is_empty() and Game.queue[0].type == "end" and Game.funds == 50.0, "broke: the band splits and nothing is spent")
	Game.queue.clear()
	Game.funds = 100000.0
	var cost := Events.breakup_beg_cost()
	Game.resolve_event({"type": "breakup"}, "beg")
	_check(absf(Game.funds - (100000.0 - cost)) < 0.01, "with money: the peace offering is paid (%s)" % U.money(cost))
	Game.queue.clear()


# P1-8: every font can draw the star and the heart, with or without system fonts.
func _test_symbol_fonts() -> void:
	print("P1-8 symbols in every font")
	UITheme.get_theme()
	var bad: Array = []
	for f: FontFile in [UITheme.F_DISPLAY, UITheme.F_REG, UITheme.F_MED, UITheme.F_SEMI, UITheme.F_BOLD,
			UITheme.F_COND_BOLD, UITheme.F_SERIF]:
		if not (f.fallbacks.has(UITheme.F_SYMBOLS) and f.has_char(0x2605) and f.has_char(0x2665)):
			bad.append(f.resource_path.get_file())
	_check(UITheme.F_SYMBOLS.has_char(0x2605) and UITheme.F_SYMBOLS.has_char(0x2665), "the symbols font has ★ and ♥")
	_check(bad.is_empty(), "every theme font falls back to it %s" % ("" if bad.is_empty() else str(bad)))
	_check(UITheme.serif_black().has_char(0x2605), "the newspaper serif has ★ too")


# P1-6 and P1-7 need the real UI.
func _test_ui() -> void:
	print("P1-6 toasts, P1-7 NEXT WEEK")
	var main: Control = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	main.show_toast("Not enough funds for that.", "bad")
	var toast: Control = main.toast_box.get_child(main.toast_box.get_child_count() - 1)
	var blocking: Array = []
	var stack: Array = [toast]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and (n as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			blocking.append(n.get_class())
		stack.append_array(n.get_children())
	_check(blocking.is_empty(), "nothing in a toast catches taps %s" % ("" if blocking.is_empty() else str(blocking)))
	# NEXT WEEK after an event screen failed half way.
	Game.queue.clear()
	Game.finish_event()
	Game.gig_offers = []
	main.show_screen("hq")
	await get_tree().process_frame
	main.close_all_modals()
	var hq: Control = main.current
	hq._processing = true   # as if an event screen errored before calling done
	Game.queue.append({"type": "breakup"})
	hq._on_next()
	await get_tree().process_frame
	_check(main.has_modal(), "a stuck event chain restarts when NEXT WEEK is pressed")
	main.close_all_modals()
	Game.queue.clear()
	Game.finish_event()
	hq._processing = false
	var wk := Game.week
	hq._on_next()
	await get_tree().process_frame
	_check(Game.week == wk + 1, "NEXT WEEK then advances the week")
	main.close_all_modals()
	main.queue_free()
