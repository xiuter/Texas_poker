extends "res://tests/test_ui.gd"

func bounds(label: String) -> void:
	var area = app.get_global_rect().grow(2)
	# GeneralGrid is intentionally taller than its viewport; inspect its scroll
	# container, not the scrollable content, for screen overflow.
	for node_name in ["Page", "LibraryScroll", "Seat0", "Seat1", "Seat2", "Seat3", "Board", "ActionBar", "CurrentHand", "PrivateIntel"]:
		var control = app.find_child(node_name, true, false) as Control
		if control != null:
			verify(area.encloses(control.get_global_rect()), label + " " + node_name + " stays within viewport " + str(control.get_global_rect()))
	for pattern in ["DraftChoice_*", "SkillBoard_*", "SkillSuit_*", "FixedHole_*", "FixedTarget_*", "ActivateFixedSkill", "SkipFixedSkill", "ContinueFixedSkill"]:
		for control in app.find_children(pattern, "Button", true, false):
			verify(area.encloses(control.get_global_rect()), label + " visible action " + control.name)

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
	app.lineups = {"random": app.DEFAULT_DECK.duplicate(), "fixed": app.DEFAULT_FIXED.duplicate(), "draft": []}
	app.selected = app.DEFAULT_DECK.duplicate()
	app.draw_settings = app.DEFAULT_DRAW_SETTINGS.duplicate()
	app._refresh()
	await frames()
	await _click("Mode_draft")
	verify(app.game_mode == "draft" and app.selected.is_empty(), "third mode requires no premade lineup")
	verify(app.find_children("General_*", "Button", true, false).size() == 16, "draft library contains all 16 skills")
	verify(not app.find_child("StartGame", true, false).disabled, "draft can start without choosing library card")
	var scroll = app.find_child("LibraryScroll", true, false) as ScrollContainer
	verify(scroll != null, "sixteen-card library uses named scroll viewport")
	await _shots("draft_library")
	if scroll != null:
		scroll.scroll_vertical = 100000
		await frames()
		verify(scroll.scroll_vertical > 0, "library scroll reveals lower skill cards")
		await shot("draft_library_bottom_1920")
	await _click("StartGame")
	verify(app.game.mode == "draft" and app.game.phase == "skill_selection", "real start button enters three-choice hand")
	verify(app.find_children("DraftChoice_*", "Button", true, false).size() == 3, "exactly three choices displayed on table")
	await _shots("draft_three_choices")
	await _shift_flow()
	await _board_flow()
	await _peek_flow()
	await _suit_flow()
	await _forecast_flow()
	await _passive_three_holes()
	app.queue_free()
	await frames()
	if had_lineup:
		var file = FileAccess.open("user://lineup.cfg", FileAccess.WRITE)
		file.store_string(saved_lineup)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://lineup.cfg"))
	if had_settings:
		var file = FileAccess.open("user://settings.cfg", FileAccess.WRITE)
		file.store_string(saved_settings)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg"))
	verify(FileAccess.file_exists("user://lineup.cfg") == had_lineup and (not had_lineup or FileAccess.get_file_as_string("user://lineup.cfg") == saved_lineup), "lineup file restored after UI tests")
	verify(FileAccess.file_exists("user://settings.cfg") == had_settings and (not had_settings or FileAccess.get_file_as_string("user://settings.cfg") == saved_settings), "settings file restored after UI tests")
	print("Draft UI: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _click(node_name: String) -> void:
	await frames()
	await _mouse_click(app.find_child(node_name, true, false) as Control)

func _click_text(value: String) -> void:
	await frames()
	await _mouse_click(button_text(value))

func _shots(label: String) -> void:
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = resolution
		await frames()
		bounds(label + " %d" % resolution.x)
		await shot(label + "_%d" % resolution.x)

func _fixture(skill: String, at_street: int = 0) -> void:
	app.game_mode = "draft"
	app.selected = []
	app.start_game(20261014)
	# Fix only the offered draw and AI choices. The human must click a real
	# choice button; the controller still performs normal selection/commits.
	app.game._draft_offers[0] = [skill]
	for candidate in app.Catalog.ids("draft"):
		if candidate != skill and app.game._draft_offers[0].size() < 3:
			app.game._draft_offers[0].append(candidate)
	for id in [1, 2, 3]:
		app.game._draft_offers[id] = ["red_suits", "four_straight", "upgrade_aces"]
		app.game._draft_selected[id] = "red_suits"
	app._refresh()
	await frames()
	await _click("DraftChoice_" + skill)
	verify(app.game.phase == "skill_commit" and app.game.players[0].generals == [skill], "real three-choice click locks " + skill)
	verify(app.find_child("ModalOverlay", true, false) == null and not app.skills_open, "draft planning uses unobstructed table")
	for _i in range(at_street):
		await _skip_window()
		await _bet_street()

func _resolve() -> void:
	var guard = 0
	while app.game.phase == "skill_resolve" and guard < 12:
		app.game.resolve_next_skill()
		guard += 1
		await frames(1)
	await frames()
	verify(guard < 12, "UI resolution reaches next state")
	verify(app.game.debug_validate().is_empty(), "UI action preserves rule invariants")

func _skip_window() -> void:
	verify(app.game.phase == "skill_commit", "UI before-bet window exists")
	if app.find_child("ContinueFixedSkill", true, false) != null:
		await _click("ContinueFixedSkill")
	else:
		await _click("SkipFixedSkill")
	await _resolve()

func _bet_street() -> void:
	var guard = 0
	while app.game.phase == "betting" and guard < 30:
		var legal: Dictionary = app.game.legal_actions()
		if app.game.actor == 0:
			await _click_text("过牌" if legal.can_check else "跟注 %d" % legal.call_amount)
		else:
			app.game.act("check" if legal.can_check else "call")
			await frames(1)
		guard += 1
	await frames()
	verify(guard < 30, "UI betting reaches next window")

func _preview() -> void:
	var label = app.find_child("CurrentHand", true, false) as Label
	verify(label != null and label.text == "当前最高牌型：" + app._hand_summary(app.game.current_hand_for(0)), "current hand label reflects live rule result")

func _shift_flow() -> void:
	await _fixture("shift_rank")
	verify(app.planning.shift_rank.slot == -1 and app.find_child("ActivateFixedSkill", true, false).disabled, "rank shift begins with no implicit hole choice")
	root.size = Vector2i(1280, 720)
	await frames()
	await _click("FixedHole_0")
	verify(app.planning.shift_rank.slot == 0, "real click selects first hole for shift")
	await _click("FixedHole_1")
	verify(app.planning.shift_rank.slot == 1 and app.game.phase == "skill_commit", "hole selection can change without submitting")
	await _shots("draft_shift_selected")
	await _click("ActivateFixedSkill")
	verify(app.game.resolution_queue.any(func(entry): return entry.player_id == 0 and entry.slot == 1), "activate submits final hole selection")
	await _resolve()
	verify(app.game.skill_usage_for(0).remaining == 1, "first shift consumes one of two hand uses")
	_preview()
	await _bet_street()
	verify(app.game.street == 1 and app.planning.shift_rank.slot == -1 and app.find_child("ActivateFixedSkill", true, false).disabled, "flop window clears previous hole selection")
	await _click("FixedHole_0")
	await _click("ActivateFixedSkill")
	await _resolve()
	verify(app.game.skill_usage_for(0).remaining == 0, "second shift exhausts hand uses")
	_preview()
	await _bet_street()
	verify(app.game.street == 2 and app.planning.shift_rank.slot == -1, "turn window clears choice again")
	verify(app.find_child("ActivateFixedSkill", true, false).disabled and app.find_children("FixedHole_*", "Button", true, false).is_empty(), "exhausted shift removes selectors and disables activation")
	await _shots("draft_shift_exhausted")
	await _skip_window()
	await _bet_street()
	verify(app.game.street == 3 and app.game.phase == "skill_commit", "fourth window appears before river betting")
	await _skip_window()
	await _bet_street()
	verify(app.game.phase == "showdown", "river betting settles without fifth skill window")
	await _click_text("下一手   →")
	verify(app.game.hand_number == 2 and app.game.phase == "skill_selection" and app.find_children("DraftChoice_*", "Button", true, false).size() == 3, "next hand presents fresh three-way choice")

func _board_flow() -> void:
	await _fixture("choose_board_replace")
	verify(app.find_child("ActivateFixedSkill", true, false).disabled and app.find_children("SkillBoard_*", "Button", true, false).is_empty(), "board replace disabled before community cards")
	await _skip_window()
	await _bet_street()
	verify(app.find_children("SkillBoard_*", "Button", true, false).size() == 3, "flop offers three selectable community cards")
	await _click("SkillBoard_0")
	verify(app.planning.choose_board_replace.board_slot == 0, "real click selects first community card")
	await _click("SkillBoard_2")
	verify(app.planning.choose_board_replace.board_slot == 2 and not app.find_child("ActivateFixedSkill", true, false).disabled, "community selection can be changed before commit")
	await _shots("draft_board_target")
	var prior: Array = app.game.board.duplicate()
	await _click("ActivateFixedSkill")
	await _resolve()
	verify(app.game.board[0] == prior[0] and app.game.board[1] == prior[1] and app.game.board[2] != prior[2], "real board activation replaces selected card only")
	_preview()

func _peek_flow() -> void:
	await _fixture("peek_two")
	verify(app.find_child("ActivateFixedSkill", true, false).disabled, "peek requires two explicit opponents")
	await _click("FixedTarget_1")
	verify(app.planning.peek_two.targets == [1] and app.find_child("ActivateFixedSkill", true, false).disabled, "one target does not enable two-target skill")
	await _click("FixedTarget_2")
	verify(app.planning.peek_two.targets == [1, 2] and not app.find_child("ActivateFixedSkill", true, false).disabled, "two real seat clicks enable peek")
	await _click("FixedTarget_3")
	verify(app.planning.peek_two.targets == [1, 2], "third target cannot exceed two-target limit")
	await _click("FixedTarget_1")
	await _click("FixedTarget_3")
	verify(app.planning.peek_two.targets == [2, 3], "click again deselects and permits replacement target")
	for id in [1, 2, 3]:
		var labels: Array = app.find_child("Seat%d" % id, true, false).find_children("*", "Label", true, false).map(func(n): return n.text)
		verify(labels.count("三\n国") == 2, "opponent remains face down during target selection")
	await _shots("draft_two_targets")
	await _click("ActivateFixedSkill")
	await _resolve()
	verify(app.find_child("PrivateIntel", true, false) != null, "peek creates visible private intel area")
	app.game._private_notes[1] = ["不得显示的对手情报"]
	app._refresh()
	await frames()
	var visible: Array = app.find_children("*", "Label", true, false).map(func(n): return n.text)
	verify(not visible.any(func(text): return "不得显示的对手情报" in text), "UI excludes opponent private notes")
	verify(visible.any(func(text): return "窥牌" in text and "机器人2" in text and "机器人3" in text), "own private intel contains selected opponents")
	await _shots("draft_private_intel")

func _suit_flow() -> void:
	await _fixture("suit_count")
	verify(app.find_children("SkillSuit_*", "Button", true, false).size() == 4 and app.find_child("ActivateFixedSkill", true, false).disabled, "suit count offers four suits and needs explicit selection")
	for suit in range(4):
		await _click("SkillSuit_%d" % suit)
		verify(app.planning.suit_count.suit == suit, "real suit click " + str(suit))
	await _shots("draft_suit_choice")
	await _click("ActivateFixedSkill")
	await _resolve()
	verify(app.game.private_notes_for(0).size() == 1 and "♦" in app.game.private_notes_for(0)[0], "suit activation records final selected suit")
	verify(app.find_child("PrivateIntel", true, false) != null, "suit report displayed privately")

func _forecast_flow() -> void:
	await _fixture("forecast_board")
	verify(not app.find_child("ActivateFixedSkill", true, false).disabled, "forecast needs no artificial target selection")
	await _click("ActivateFixedSkill")
	await _resolve()
	verify(app.find_child("PrivateIntel", true, false) != null and app.game._reserved_board.has(1), "forecast private note is visible while future board stays reserved")
	await _shots("draft_forecast")

func _passive_three_holes() -> void:
	await _fixture("flop_all_in_draw", 1)
	verify(app.find_child("ContinueFixedSkill", true, false) != null and app.find_child("ActivateFixedSkill", true, false) == null, "passive shows enter-betting button only")
	# A pair of physical twos becomes trips when the real all-in action draws
	# the third two. Assign cards without creating duplicates in the deck.
	var holes: Array = [[0, 13], [1, 14], [3, 17], [4, 18]]
	app.game.board = [6, 21, 36]
	app.game._discard.clear()
	app.game._reserved_board.clear()
	app.game.rank_overrides.clear()
	var taken: Array = app.game.board.duplicate()
	for id in range(4):
		app.game.players[id].hole = holes[id]
		taken.append_array(holes[id])
	app.game._deck = []
	for card in range(52):
		if card not in taken:
			app.game._deck.append(card)
	app.game._deck.erase(26)
	app.game._deck.append(26)
	app._refresh()
	await frames()
	verify("一对" in app.find_child("CurrentHand", true, false).text, "current hand starts as one pair")
	await _skip_window()
	for _i in range(3):
		app.game.act("check")
	await frames()
	verify(app.game.actor == 0, "flop all-in UI belongs to human")
	await _click_text("全下 %d" % app.game.players[0].stack)
	verify(app.game.players[0].hole.size() == 3 and app.game.players[0].all_in, "real all-in button draws third hole")
	_preview()
	verify("三条" in app.find_child("CurrentHand", true, false).text, "third hole immediately updates current hand to trips")
	var labels: Array = app.find_child("Seat0", true, false).find_children("*", "Label", true, false).map(func(n): return n.text)
	verify(labels.count("2") == 3, "hero seat renders all three physical twos")
	verify(app.game.debug_validate().is_empty(), "three-hole UI fixture remains card/chip conservative")
	await _shots("draft_three_holes")
