extends SceneTree

const Main = preload("res://scenes/main.tscn")
var app: Control
var checks = 0
var failures = 0
var capture = false
var saved_lineup = ""
var had_lineup = false
var saved_settings = ""
var had_settings = false
var synthetic_mouse_entered = false

func _initialize() -> void:
	capture = "--capture" in OS.get_cmdline_user_args()
	call_deferred("_run")

func verify(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("UI FAIL: " + message)

func frames(count: int = 4) -> void:
	for _i in range(count):
		await process_frame

func button_text(text_value: String) -> Button:
	for b: Node in app.find_children("*", "Button", true, false):
		if b.text == text_value:
			return b
	return null

func shot(label: String) -> void:
	await frames()
	if capture:
		# Force a render even if Windows has occluded or minimized the test window.
		RenderingServer.force_draw()
		var image = root.get_texture().get_image()
		verify(image != null and not image.is_empty(), label + " rendered image")
		if image != null:
			image.save_png("res://test-output/" + label + ".png")

func bounds(label: String) -> void:
	var area = app.get_global_rect().grow(2)
	for name_value in ["Page", "GeneralGrid", "Seat0", "Seat1", "Seat2", "Seat3", "Board", "ActionBar"]:
		var control = app.find_child(name_value, true, false) as Control
		if control != null:
			verify(area.encloses(control.get_global_rect()), label + " " + name_value + " within viewport " + str(control.get_global_rect()) + "/" + str(area))
	var overlay = app.find_child("ModalOverlay", true, false)
	if overlay != null:
		for n: Node in overlay.find_children("*", "PanelContainer", true, false):
			if n.get_parent() is CenterContainer:
				verify(area.encloses(n.get_global_rect()), label + " modal within viewport")

func _run() -> void:
	had_settings = FileAccess.file_exists("user://settings.cfg")
	if had_settings:
		saved_settings = FileAccess.get_file_as_string("user://settings.cfg")
	had_lineup = FileAccess.file_exists("user://lineup.cfg")
	if had_lineup:
		saved_lineup = FileAccess.get_file_as_string("user://lineup.cfg")
	if capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-output"))
	root.content_scale_size = Vector2i(1600, 900)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.size = Vector2i(1280, 720)
	app = Main.instantiate()
	app.auto_play = false
	root.add_child(app)
	app.game_mode = "random"
	app.lineups = {"random": app.DEFAULT_DECK.duplicate(), "fixed": app.DEFAULT_FIXED.duplicate()}
	app.selected = app.DEFAULT_DECK.duplicate()
	app.draw_settings = app.DEFAULT_DRAW_SETTINGS.duplicate()
	app._refresh()
	await frames()
	verify(app.find_children("General_*", "Button", true, false).size() == 12, "all 12 generals selectable")
	var first = app.find_child("General_four_straight", true, false)
	first.pressed.emit()
	await frames()
	verify(app.selected.size() == 5, "card toggle removes selection")
	verify(app.find_child("StartGame", true, false).disabled, "cannot start with five generals")
	app.find_child("General_four_straight", true, false).pressed.emit()
	await frames()
	verify(app.selected.size() == 6, "card toggle adds selection")
	verify(not app.find_child("StartGame", true, false).disabled, "start enabled at six")
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("draft %d" % resolution.x)
		await shot("draft_%d" % resolution.x)
	app.help_open = true
	app._refresh()
	await frames()
	bounds("help")
	verify(button_text("返回游戏") != null, "help can close")
	button_text("返回游戏").pressed.emit()
	await frames()
	verify(not app.help_open, "help close handler")
	button_text("设置").pressed.emit()
	await frames()
	for key in app.DRAW_KEYS:
		verify(app.find_child("Draw_" + key, true, false).button_pressed, "draw settings default enabled " + key)
	app.find_child("Draw_flop", true, false).button_pressed = false
	app.find_child("Draw_river", true, false).button_pressed = false
	verify(app.draw_settings == app.DEFAULT_DRAW_SETTINGS, "unsaved setting changes do not apply")
	button_text("取消").pressed.emit()
	await frames()
	verify(app.draw_settings == app.DEFAULT_DRAW_SETTINGS and not app.settings_open, "cancel discards setting changes")
	button_text("设置").pressed.emit()
	await frames()
	app.find_child("Draw_turn", true, false).button_pressed = false
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("draw settings %d" % resolution.x)
		await shot("settings_%d" % resolution.x)
	button_text("保存设置").pressed.emit()
	await frames()
	verify(app.draw_settings == {"flop": true, "turn": false, "river": true}, "one switch updates independently")
	app.draw_settings = {}
	app._load_settings()
	verify(app.draw_settings == {"flop": true, "turn": false, "river": true}, "settings survive reload from disk")
	button_text("设置").pressed.emit()
	await frames()
	button_text("恢复默认").pressed.emit()
	await frames()
	button_text("保存设置").pressed.emit()
	await frames()
	verify(app.draw_settings == app.DEFAULT_DRAW_SETTINGS, "restore defaults saves all three switches")
	app.selected = ["replace_board", "remove_board", "replace_self", "replace_enemy", "ban_straight", "ban_flush"]
	app.start_game(20261010)
	await frames()
	verify(app.game.players.size() == 4, "four seats created")
	await shot("betting_1920")
	var moves = 0
	while app.game.phase == "betting" and moves < 40:
		var legal: Dictionary = app.game.legal_actions()
		if app.game.actor == 0:
			await frames()
			var action_button = button_text("过牌") if legal.can_check else button_text("跟注 %d" % legal.call_amount)
			verify(action_button != null, "legal human betting button present")
			if action_button != null:
				action_button.pressed.emit()
		else:
			app.game.act("check" if legal.can_check else "call")
		moves += 1
		await frames(1)
	verify(app.game.phase == "skill_commit", "four betting streets reach simultaneous skill planning")
	verify(app.game.board.size() == 5, "five community cards before skills")
	for player: Dictionary in app.game.players:
		verify(player.generals.size() == 3, "each survivor draws three generals")
	app.skills_open = false
	app._refresh()
	button_text("设置").pressed.emit()
	await frames()
	app.find_child("Draw_flop", true, false).button_pressed = false
	app.find_child("Draw_turn", true, false).button_pressed = false
	await shot("settings_during_hand")
	button_text("保存设置").pressed.emit()
	await frames()
	verify(app.game.hand_draw_settings == app.DEFAULT_DRAW_SETTINGS, "in-game settings preserve current hand")
	verify(app.game.draw_settings == {"flop": false, "turn": false, "river": true}, "in-game settings schedule next hand")
	# Rig a UI-only fixture to cover both target selectors, ordering, and removal.
	app.game.players[0].generals = ["replace_self", "replace_enemy", "remove_board"]
	app._init_plan()
	app.skills_open = false
	app._refresh()
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("river table %d" % resolution.x)
		await shot("table_%d" % resolution.x)
	app.skills_open = true
	app._refresh()
	verify(app.find_child("ModalOverlay", true, false) != null and app.find_child("Use_replace_self", true, false) != null, "random mode retains checkbox planning dialog")
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("skill planning %d" % resolution.x)
		await shot("skills_%d" % resolution.x)
	for id in app.planning_order:
		var check = app.find_child("Use_" + id, true, false)
		verify(check != null and not check.disabled, "active skill choice " + id)
		check.button_pressed = true
	app._move_plan(2, -1)
	await frames()
	verify(app.planning_order == ["replace_self", "remove_board", "replace_enemy"], "player skill order editable")
	button_text("锁定并提交").pressed.emit()
	await frames()
	verify(app.game.phase == "skill_resolve", "lock submits whole skill plan")
	verify(app.find_child("SkillQueue", true, false) != null, "all committed skills shown in public queue")
	await shot("skill_queue")
	var guard = 0
	while app.game.phase == "skill_resolve" and guard < 20:
		app.game.resolve_next_skill()
		guard += 1
	await frames()
	verify(app.game.phase == "showdown", "skill playback reaches payout")
	verify(app.game.board.size() >= 3, "skills preserve community floor")
	# Stress the most crowded seat presentation.
	for player: Dictionary in app.game.players:
		player.bans = ["straight", "flush"]
	app._refresh()
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("double ban showdown %d" % resolution.x)
		await shot("showdown_%d" % resolution.x)
	app._build_results()
	await frames()
	bounds("results")
	await shot("results")
	verify(button_text("返回牌桌") != null, "result dialog exit exists")
	button_text("返回牌桌").pressed.emit()
	await frames()
	app.game.final_message = "你 获得 1000；曹魏 · 玄策 获得 1000；蜀汉 · 子衡 获得 1000；东吴 · 伯言 获得 1000。"
	app._refresh()
	await frames()
	bounds("four-way tie summary")
	var next = button_text("下一手   →")
	verify(next != null, "next hand action available")
	if next != null:
		next.pressed.emit()
	await frames()
	verify(app.game.hand_number == 2, "can play another hand")
	verify(app.game.board.is_empty() and app.game.players[0].generals.is_empty(), "new hand clears board and skills")
	verify(app.game.hand_draw_settings == {"flop": false, "turn": false, "river": true}, "next hand adopts saved draw settings")
	moves = 0
	while app.game.phase == "betting" and moves < 40:
		var legal: Dictionary = app.game.legal_actions()
		app.game.act("check" if legal.can_check else "call")
		moves += 1
	verify(app.game.players[0].generals.size() == 1 and app.game.players[0].general_streets == [3], "river-only skill is assigned to third slot")
	app.skills_open = false
	app._refresh()
	root.size = Vector2i(1280, 720)
	await frames()
	bounds("river-only table")
	await shot("river_only_1280")
	var visible_labels: Array = app.find_children("*", "Label", true, false).map(func(n): return n.text)
	verify("翻牌 · 不抽牌" in visible_labels and "转牌 · 不抽牌" in visible_labels, "disabled stage slots identify skipped draws")
	button_text("重新组牌").pressed.emit()
	await frames()
	verify(app.screen == "deck" and app.game == null, "return to draft stops game")
	await _fixed_mode_flow()
	app.queue_free()
	await frames()
	if had_lineup:
		var f = FileAccess.open("user://lineup.cfg", FileAccess.WRITE)
		f.store_string(saved_lineup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://lineup.cfg"))
	if had_settings:
		var f = FileAccess.open("user://settings.cfg", FileAccess.WRITE)
		f.store_string(saved_settings)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	print("UI: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _fixed_mode_flow() -> void:
	var random_lineup: Array = app.selected.duplicate()
	var random_settings: Dictionary = app.draw_settings.duplicate()
	app.find_child("Mode_fixed", true, false).pressed.emit()
	await frames()
	verify(app.game_mode == "fixed" and app.selected == app.DEFAULT_FIXED, "fixed mode selects one default skill")
	verify(not app.find_child("StartGame", true, false).disabled, "one fixed skill enables start")
	app.find_child("General_black_suits", true, false).pressed.emit()
	await frames()
	verify(app.selected == ["black_suits"], "another card directly replaces fixed selection")
	app.find_child("General_black_suits", true, false).pressed.emit()
	await frames()
	verify(app.selected.is_empty() and app.find_child("StartGame", true, false).disabled, "fixed mode requires one selected skill")
	app.find_child("General_replace_self", true, false).pressed.emit()
	await frames()
	app.find_child("Mode_random", true, false).pressed.emit()
	await frames()
	verify(app.selected == random_lineup, "mode switch preserves original six-card lineup")
	app.find_child("Mode_fixed", true, false).pressed.emit()
	await frames()
	verify(app.selected == ["replace_self"], "mode switch restores fixed selection")
	app.game_mode = "random"
	app.selected = []
	app._load_deck()
	verify(app.game_mode == "fixed" and app.selected == ["replace_self"], "mode and fixed skill persist on disk")
	verify(app.lineups["random"] == random_lineup, "stored random lineup remains intact")
	app._refresh()
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("fixed draft %d" % resolution.x)
		await shot("fixed_draft_%d" % resolution.x)
	app.start_game(20261012)
	await frames()
	verify(app.game.mode == "fixed" and app.game.street == 0, "fixed mode begins preflop")
	for player: Dictionary in app.game.players:
		verify(player.generals.size() == 1 and player.general_streets == [0], "all four fixed skills revealed at start")
		var seat = app.find_child("Seat%d" % player.id, true, false)
		var labels: Array = seat.find_children("*", "Label", true, false).map(func(n): return n.text)
		var effect: String = app.Catalog.display_effect(player.generals[0])
		verify(labels.any(func(s): return effect in s), "seat displays fixed skill effect before betting")
	verify(not app.skills_open and app.planning_hand == -1, "fixed active skill is not offered early")
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("fixed table %d" % resolution.x)
		await shot("fixed_table_%d" % resolution.x)
	var labels: Array = app.find_children("*", "Label", true, false).map(func(n): return n.text)
	verify(not labels.any(func(s): return "后抽取" in s or "尚未抽到" in s), "fixed table has no pending random-draw placeholders")
	button_text("设置").pressed.emit()
	await frames()
	bounds("fixed settings")
	await shot("fixed_settings")
	labels = app.find_children("*", "Label", true, false).map(func(n): return n.text)
	verify(labels.any(func(s): return "当前为固定技能模式" in s), "settings explain fixed mode ignores draw switches")
	button_text("保存设置").pressed.emit()
	await frames()
	verify(app.draw_settings == random_settings, "fixed mode preserves saved random draw settings")
	var initial: Array = app.game.players.map(func(p): return p.generals.duplicate())
	var moves = 0
	while app.game.phase == "betting" and moves < 40:
		var legal: Dictionary = app.game.legal_actions()
		app.game.act("check" if legal.can_check else "call")
		moves += 1
	await frames()
	verify(app.game.phase == "skill_commit", "fixed mode reaches final skill submission step")
	verify(app.game.players.map(func(p): return p.generals) == initial, "community streets do not change fixed skills")
	verify(app.planning_order == ["replace_self"], "only selected fixed active skill can be planned")
	_verify_fixed_table("fixed self replacement")
	verify(app.planning.replace_self == {"enabled": false, "target": -1, "slot": -1}, "fixed skill starts without an implicit choice")
	var activate = app.find_child("ActivateFixedSkill", true, false) as Button
	verify(activate != null and activate.disabled, "self replacement cannot activate before choosing a hole card")
	await _mouse_click(app.find_child("FixedHole_0", true, false) as Control)
	verify(app.planning.replace_self.slot == 0, "real mouse click selects left hole card through the overlay")
	app.find_child("FixedHole_1", true, false).pressed.emit()
	await frames()
	verify(app.planning.replace_self.slot == 1 and app.game.phase == "skill_commit" and app.game.resolution_queue.is_empty(), "hole choice can change without submitting or revealing a plan")
	verify(not app.find_child("ActivateFixedSkill", true, false).disabled, "choosing a hole card enables activation")
	button_text("设置").pressed.emit()
	await frames()
	button_text("取消").pressed.emit()
	await frames()
	verify(app.planning.replace_self.slot == 1 and app.find_child("ModalOverlay", true, false) == null, "closing settings preserves the hole choice and unobstructed table")
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("fixed skill actions %d" % resolution.x)
		await shot("fixed_skills_%d" % resolution.x)
	activate = app.find_child("ActivateFixedSkill", true, false) as Button
	verify(activate.text == "发动技能" and app.find_child("SkipFixedSkill", true, false).text == "跳过", "fixed active action labels are direct")
	activate.pressed.emit()
	activate.pressed.emit()
	await frames()
	verify(app.game.phase == "skill_resolve", "fixed skill locks and enters public resolution")
	var own_actions: Array = app.game.resolution_queue.filter(func(entry): return entry.player_id == 0)
	verify(own_actions.size() == 1 and own_actions[0].skill == "replace_self" and own_actions[0].slot == 1, "activation submits chosen hole once even if pressed twice")
	var guard = 0
	while app.game.phase == "skill_resolve" and guard < 10:
		app.game.resolve_next_skill()
		guard += 1
	await frames()
	verify(app.game.phase == "showdown" and app.game.debug_validate().is_empty(), "fixed skill resolution reaches valid payout")
	button_text("下一手   →").pressed.emit()
	await frames()
	verify(app.game.hand_number == 2 and app.game.players.map(func(p): return p.generals) == initial, "next hand retains every fixed skill")
	button_text("重新组牌").pressed.emit()
	await frames()
	await _fixed_target_flow()
	await _fixed_public_and_passive_flow()

func _verify_fixed_table(label: String) -> void:
	verify(not app.skills_open and app.find_child("ModalOverlay", true, false) == null, label + " stays on the table without a skill modal")
	var actions = app.find_child("ActionBar", true, false)
	verify(actions.find_children("*", "CheckBox", true, false).is_empty() and actions.find_children("*", "OptionButton", true, false).is_empty(), label + " has no checkbox or dropdown planning")
	verify(button_text("↑") == null and button_text("↓") == null, label + " has no skill order controls")
	for control_name in ["Seat0", "Seat1", "Seat2", "Seat3", "Board"]:
		var control = app.find_child(control_name, true, false) as Control
		verify(control != null and control.is_visible_in_tree(), label + " keeps " + control_name + " visible")

func _mouse_click(control: Control) -> void:
	verify(control != null, "mouse click target exists")
	if control == null:
		return
	# Local viewport coordinates avoid window position and content scaling offsets.
	var point = control.get_global_transform_with_canvas() * (control.size * 0.5)
	if not synthetic_mouse_entered:
		root.notify_mouse_entered()
		synthetic_mouse_entered = true
	var motion = InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for down in [true, false]:
		var event = InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		event.pressed = down
		root.push_input(event, true)
	await frames()

func _start_fixed_fixture(skill: String, fold_and_all_in: bool = false) -> void:
	app.game_mode = "fixed"
	app.selected = [skill]
	app.start_game(20261012)
	if fold_and_all_in:
		# Redistribute the starting stack before betting, then reach real fold/all-in states.
		var transferred: int = app.game.players[2].stack - 40
		app.game.players[2].stack = 40
		app.game.players[0].stack += transferred
	var moves = 0
	while app.game.phase == "betting" and moves < 40:
		var legal: Dictionary = app.game.legal_actions()
		if fold_and_all_in and app.game.actor == 1:
			app.game.act("fold")
		elif fold_and_all_in and app.game.actor == 2:
			app.game.act("all_in")
		else:
			app.game.act("check" if legal.can_check else "call")
		moves += 1
	await frames()
	verify(app.game.phase == "skill_commit" and app.game.debug_validate().is_empty(), skill + " fixture reaches valid final planning")

func _fixed_target_flow() -> void:
	await _start_fixed_fixture("replace_enemy", true)
	_verify_fixed_table("fixed enemy targeting")
	verify(app.game.players[1].folded and app.game.players[2].all_in, "target fixture includes a folded player and an all-in opponent")
	verify(app.find_child("FixedTarget_1", true, false) == null and app.find_child("FixedTarget_2", true, false) != null, "folded opponent cannot be selected while all-in opponent remains selectable")
	verify(app.find_child("ActivateFixedSkill", true, false).disabled and app.planning.replace_enemy.target == -1, "enemy skill requires an explicit target")
	root.size = Vector2i(1280, 720)
	await frames()
	await _mouse_click(app.find_child("FixedTarget_2", true, false) as Control)
	verify(app.planning.replace_enemy.target == 2, "real mouse click selects an all-in opponent")
	await _mouse_click(app.find_child("Seat1", true, false) as Control)
	verify(app.planning.replace_enemy.target == 2, "clicking a folded seat does not replace the valid target")
	app.find_child("FixedTarget_3", true, false).pressed.emit()
	await frames()
	verify(app.planning.replace_enemy.target == 3 and not app.find_child("ActivateFixedSkill", true, false).disabled, "target can be changed before activating")
	verify(app.game.phase == "skill_commit" and app.game.resolution_queue.is_empty(), "target selection keeps the skill plan private until activation")
	for id in [2, 3]:
		var seat = app.find_child("Seat%d" % id, true, false)
		var labels: Array = seat.find_children("*", "Label", true, false).map(func(n): return n.text)
		verify(labels.count("三\n国") == 2, "opponent %d hole cards stay face down during target selection" % id)
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds("fixed target %d" % resolution.x)
		await shot("fixed_target_%d" % resolution.x)
	app.find_child("ActivateFixedSkill", true, false).pressed.emit()
	await frames()
	verify(app.game.resolution_queue.any(func(entry): return entry.player_id == 0 and entry.skill == "replace_enemy" and entry.target == 3), "activation submits the final selected enemy")

func _fixed_public_and_passive_flow() -> void:
	await _start_fixed_fixture("replace_board")
	var activate = app.find_child("ActivateFixedSkill", true, false) as Button
	verify(activate != null and not activate.disabled and app.planning.replace_board.target == -1, "public-card replacement can activate without selecting a target")
	verify(app.find_children("FixedTarget_*", "Button", true, false).is_empty() and app.find_children("FixedHole_*", "Button", true, false).is_empty(), "public-card skill adds no seat or hole selectors")
	activate.pressed.emit()
	await frames()
	verify(app.game.resolution_queue.any(func(entry): return entry.player_id == 0 and entry.skill == "replace_board" and entry.target == -1), "public-card activation submits its automatic target")
	await _start_fixed_fixture("remove_board")
	verify(not app.find_child("ActivateFixedSkill", true, false).disabled, "public-card deletion is usable above the three-card floor")
	# UI-only boundary fixture: preserve physical-card accounting while removing two cards.
	while app.game.board.size() > 3:
		app.game._discard.append(app.game.board.pop_back())
	app._refresh()
	await frames()
	verify(app.find_child("ActivateFixedSkill", true, false).disabled, "three community cards disable fixed deletion")
	root.size = Vector2i(1280, 720)
	await frames()
	bounds("fixed deletion floor")
	await shot("fixed_delete_limit_1280")
	app.find_child("SkipFixedSkill", true, false).pressed.emit()
	await frames()
	verify(app.game.phase == "skill_resolve" and not app.game.resolution_queue.any(func(entry): return entry.player_id == 0), "skip advances without submitting the fixed active skill")
	await _start_fixed_fixture("black_suits")
	var continue_button = app.find_child("ContinueFixedSkill", true, false) as Button
	verify(continue_button != null and continue_button.text == "继续结算" and app.find_child("ActivateFixedSkill", true, false) == null and app.find_child("SkipFixedSkill", true, false) == null, "passive fixed skill offers only continue")
	verify(not app.skills_open and app.planning_order.is_empty() and app.find_child("ModalOverlay", true, false) == null, "passive continues from the unobstructed table")
	await shot("fixed_passive_1280")
	continue_button.pressed.emit()
	await frames()
	verify(app.game.phase == "skill_resolve", "passive player can continue into shared skill resolution")
