class_name HandEvaluator
extends RefCounted

const Cards = preload("res://scripts/core/cards.gd")
const NAMES := ["高牌", "一对", "两对", "三条", "顺子", "同花", "葫芦", "四条", "同花顺"]

# Evaluate whole rank groups instead of enumerating five-card combinations.
# Suit possibilities depend on physical cards, so they are built only once;
# rank choices are limited to eligible hole cards (including a third hole card).
# Overrides change current rank, never physical identity or any caller-owned data.
static func evaluate(hole: Array, board: Array, passives: Array = [], bans: Array = [], rank_overrides: Dictionary = {}) -> Dictionary:
	var ids: Array = hole.duplicate()
	ids.append_array(board)
	if ids.is_empty():
		return {"category": 0, "name": "等待发牌", "value": [0], "used": [], "effective": [], "explanation": []}
	var ranks: Array = []
	var wild_indices: Array = []
	for i in range(ids.size()):
		var current_rank: int = int(rank_overrides.get(ids[i], Cards.rank(ids[i])))
		ranks.append(current_rank)
		if i < hole.size():
			if current_rank == 2 and "two_wild_rank" in passives:
				wild_indices.append({"index": i, "choices": range(2, 15)})
			elif current_rank in [11, 12, 13] and "face_wild_rank" in passives:
				wild_indices.append({"index": i, "choices": [11, 12, 13]})
	var context := {
		"ids": ids, "hole_count": hole.size(), "passives": passives,
		"base_ranks": ranks.duplicate(),
		"allow_straight": not "straight" in bans and not "ban_five" in bans,
		"allow_flush": not "flush" in bans and not "ban_five" in bans,
		"allow_five": not "ban_five" in bans,
		"four": "four_straight" in passives,
		"suit_groups": _suit_groups(ids, ranks, hole.size(), passives),
		"best": {},
	}
	_enumerate_ranks(ranks, wild_indices, 0, context)
	return _finish(context)

static func compare(a: Dictionary, b: Dictionary) -> int:
	return _compare_values(a.get("value", []), b.get("value", []))

static func _compare_values(a: Array, b: Array) -> int:
	for i in range(maxi(a.size(), b.size())):
		var av: int = a[i] if i < a.size() else 0
		var bv: int = b[i] if i < b.size() else 0
		if av != bv:
			return 1 if av > bv else -1
	return 0

static func _canonical_suit(suit_value: int, passives: Array) -> int:
	if suit_value == 2 and "black_suits" in passives:
		return 0
	if suit_value == 3 and "red_suits" in passives:
		return 1
	return suit_value

static func _suit_groups(ids: Array, current_ranks: Array, hole_count: int, passives: Array) -> Array:
	var groups: Array = []
	var seen_targets: Array = []
	for physical_target in range(4):
		var target := _canonical_suit(physical_target, passives)
		if target in seen_targets:
			continue
		seen_targets.append(target)
		var natural: Array = []
		var face_choices: Array = [-1]
		var low_choices: Array = [-1]
		for i in range(ids.size()):
			if _canonical_suit(Cards.suit(ids[i]), passives) == target:
				natural.append(i)
			elif i < hole_count:
				var eligible_rank: int = current_ranks[i]
				if eligible_rank >= 11 and eligible_rank <= 13 and "face_wild_suit" in passives:
					face_choices.append(i)
				if eligible_rank >= 2 and eligible_rank <= 4 and "low_wild_suit" in passives:
					low_choices.append(i)
		# Only maximal sets are needed: adding a usable card cannot weaken a hand.
		if face_choices.size() > 1:
			face_choices.erase(-1)
		if low_choices.size() > 1:
			low_choices.erase(-1)
		for face in face_choices:
			for low in low_choices:
				var indices := natural.duplicate()
				if face >= 0:
					indices.append(face)
				if low >= 0:
					indices.append(low)
				if indices.size() >= 4:
					groups.append({"indices": indices, "suit": target})
	return groups

static func _enumerate_ranks(ranks: Array, wild: Array, depth: int, context: Dictionary) -> void:
	if depth == wild.size():
		_evaluate_ranks(ranks, context)
		return
	var index: int = wild[depth].index
	var base_rank: int = ranks[index]
	for value in wild[depth].choices:
		ranks[index] = value
		_enumerate_ranks(ranks, wild, depth + 1, context)
	# Keep the caller's array usable for explanations and later assignments.
	ranks[index] = base_rank

static func _evaluate_ranks(ranks: Array, context: Dictionary) -> void:
	var by_rank: Dictionary = {}
	for i in range(ranks.size()):
		var r: int = ranks[i]
		if not by_rank.has(r):
			by_rank[r] = []
		by_rank[r].append(i)
	var ordered: Array = by_rank.keys()
	ordered.sort()
	ordered.reverse()
	var all_indices: Array = []
	for r in ordered:
		all_indices.append_array(by_rank[r])

	# All flush / straight-flush choices use precomputed legal suit assignments.
	if context.allow_flush:
		for group in context.suit_groups:
			if context.allow_straight:
				var suited_straight := _straight(group.indices, ranks, context.four, context.allow_five)
				if not suited_straight.is_empty():
					_offer(8, [suited_straight.high], suited_straight.indices, ranks, group.suit, context)
			if group.indices.size() >= 5 and context.allow_five:
				var suited: Array = []
				for index in all_indices:
					if index in group.indices:
						suited.append(index)
						if suited.size() == 5:
							break
				_offer(5, _ranks_of(suited, ranks), suited, ranks, group.suit, context)

	var pairs: Array = []
	var trips: Array = []
	for r in ordered:
		var count: int = by_rank[r].size()
		if count >= 4 and context.allow_five:
			var kickers := _excluding(all_indices, ranks, [r], 1)
			if not kickers.is_empty():
				var indices: Array = by_rank[r].slice(0, 4)
				indices.append_array(kickers)
				_offer(7, [r, ranks[kickers[0]]], indices, ranks, -1, context)
		if count >= 3:
			trips.append(r)
		if count >= 2:
			pairs.append(r)
	if context.allow_five:
		for triple in trips:
			for pair in pairs:
				if triple != pair:
					var full: Array = by_rank[triple].slice(0, 3)
					full.append_array(by_rank[pair].slice(0, 2))
					_offer(6, [triple, pair], full, ranks, -1, context)
					break
	if context.allow_straight:
		var straight := _straight(all_indices, ranks, context.four, context.allow_five)
		if not straight.is_empty():
			_offer(4, [straight.high], straight.indices, ranks, -1, context)
	for triple in trips:
		var kickers := _excluding(all_indices, ranks, [triple], 2)
		var indices: Array = by_rank[triple].slice(0, 3)
		indices.append_array(kickers)
		var values: Array = [triple]
		values.append_array(_ranks_of(kickers, ranks))
		_offer(3, values, indices, ranks, -1, context)
	if pairs.size() >= 2:
		var first: int = pairs[0]
		var second: int = pairs[1]
		var indices: Array = by_rank[first].slice(0, 2)
		indices.append_array(by_rank[second].slice(0, 2))
		var kickers := _excluding(all_indices, ranks, [first, second], 1)
		indices.append_array(kickers)
		var values: Array = [first, second]
		values.append_array(_ranks_of(kickers, ranks))
		_offer(2, values, indices, ranks, -1, context)
	if not pairs.is_empty():
		var pair: int = pairs[0]
		var kickers := _excluding(all_indices, ranks, [pair], 3)
		var indices: Array = by_rank[pair].slice(0, 2)
		indices.append_array(kickers)
		var values: Array = [pair]
		values.append_array(_ranks_of(kickers, ranks))
		_offer(1, values, indices, ranks, -1, context)
	var high_indices: Array = all_indices.slice(0, mini(5, all_indices.size()))
	_offer(0, _ranks_of(high_indices, ranks), high_indices, ranks, -1, context)

static func _excluding(indices: Array, ranks: Array, excluded: Array, count: int) -> Array:
	var answer: Array = []
	for index in indices:
		if not ranks[index] in excluded:
			answer.append(index)
			if answer.size() == count:
				break
	return answer

static func _ranks_of(indices: Array, ranks: Array) -> Array:
	var values: Array = []
	for index in indices:
		values.append(ranks[index])
	return values

static func _straight(indices: Array, ranks: Array, allow_four: bool, allow_five: bool = true) -> Dictionary:
	if not allow_four and not allow_five:
		return {}
	var rank_to_index: Dictionary = {}
	for index in indices:
		if not rank_to_index.has(ranks[index]):
			rank_to_index[ranks[index]] = index
		if ranks[index] == 14:
			rank_to_index[1] = index
	var lengths: Array = []
	if allow_five:
		lengths.append(5)
	if allow_four:
		lengths.append(4)
	# Highest end wins, and five cards are preferred for display when tied.
	for high in range(14, 3, -1):
		for length in lengths:
			if high < length:
				continue
			var chosen: Array = []
			for r in range(high, high - length, -1):
				if not rank_to_index.has(r):
					break
				chosen.append(rank_to_index[r])
			if chosen.size() == length:
				return {"high": high, "indices": chosen}
	return {}

static func _offer(category: int, tail: Array, indices: Array, ranks: Array, forced_suit: int, context: Dictionary) -> void:
	var value: Array = [category]
	value.append_array(tail)
	var current: Dictionary = context.best
	if not current.is_empty():
		var comparison := _compare_values(value, current.value)
		if comparison < 0:
			return
		if comparison == 0 and indices.size() <= current.indices.size():
			return
	context.best = {"category": category, "value": value, "indices": indices.duplicate(), "ranks": ranks.duplicate(), "forced_suit": forced_suit}

static func _finish(context: Dictionary) -> Dictionary:
	var best: Dictionary = context.best
	var used: Array = []
	var effective: Array = []
	var explanation: Array[String] = []
	var merged_black := false
	var merged_red := false
	for index in best.indices:
		var id: int = context.ids[index]
		var original_rank := Cards.rank(id)
		var base_rank: int = context.base_ranks[index]
		var original_suit := Cards.suit(id)
		var natural_suit := _canonical_suit(original_suit, context.passives)
		var actual_rank: int = best.ranks[index]
		var actual_suit: int = best.forced_suit if best.forced_suit >= 0 else natural_suit
		used.append(id)
		effective.append({"id": id, "rank": actual_rank, "suit": actual_suit})
		var changes: Array[String] = []
		if base_rank != original_rank:
			changes.append("点数调整为 %s" % Cards.rank_text(base_rank))
		if actual_rank != base_rank:
			changes.append("点数视为 %s" % Cards.rank_text(actual_rank))
		if best.forced_suit >= 0 and actual_suit != natural_suit:
			changes.append("花色视为%s" % Cards.SUIT_NAMES[actual_suit])
		if not changes.is_empty():
			explanation.append("%s → %s" % [Cards.text(id), "、".join(changes)])
		if best.forced_suit >= 0 and natural_suit != original_suit:
			merged_black = merged_black or original_suit == 2
			merged_red = merged_red or original_suit == 3
	if merged_black:
		explanation.append("黑桃与梅花按同一花色计算")
	if merged_red:
		explanation.append("红桃与方片按同一花色计算")
	if used.size() == 4 and best.category in [4, 8]:
		explanation.append("四张组成%s；按最高点比较" % NAMES[best.category])
	var value: Array = best.value.duplicate()
	# Apply only after choosing the best un-upgraded hand. Changing comparison
	# points cannot create a new pair, trips, full house, straight, or flush.
	if "upgrade_aces" in context.passives and best.category in [0, 1] and value.size() > 1:
		var prior_rank: int = value[1]
		value[1] = 14
		var upgrade_count := 2 if best.category == 1 else 1
		for i in range(mini(upgrade_count, effective.size())):
			effective[i].rank = 14
		if prior_rank != 14:
			explanation.append("点数升级：%s %s 按 A 比较；保持%s牌型，踢脚不变，不重新组合。" % ["对子" if best.category == 1 else "最高牌", Cards.rank_text(prior_rank), NAMES[best.category]])
	return {"category": best.category, "name": NAMES[best.category], "value": value, "used": used, "effective": effective, "explanation": explanation}
