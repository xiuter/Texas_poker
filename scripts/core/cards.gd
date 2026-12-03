class_name PokerCards
extends RefCounted

const SUITS := ["♠", "♥", "♣", "♦"]
const SUIT_NAMES := ["黑桃", "红桃", "梅花", "方片"]

static func rank(card: int) -> int:
	return card % 13 + 2

static func suit(card: int) -> int:
	return int(card / 13)

static func rank_text(value: int) -> String:
	match value:
		14: return "A"
		13: return "K"
		12: return "Q"
		11: return "J"
		_: return str(value)

static func text(card: int) -> String:
	if card < 0 or card >= 52:
		return "未知牌"
	return SUITS[suit(card)] + rank_text(rank(card))

static func deck() -> Array:
	return range(52)

static func is_red(card: int) -> bool:
	return suit(card) == 1 or suit(card) == 3
