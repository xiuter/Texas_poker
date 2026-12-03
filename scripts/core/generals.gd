class_name GeneralCatalog
extends RefCounted

static var _entries: Dictionary = {}

static func get_all(mode: String = "random") -> Array:
	var catalog_mode := "draft" if mode == "draft" else "random"
	if not _entries.has(catalog_mode):
		var path := "res://data/draft_skills.json" if catalog_mode == "draft" else "res://data/generals.json"
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Array:
			_entries[catalog_mode] = parsed
		else:
			return []
	return _entries[catalog_mode].duplicate(true)

static func get_by_id(id: String, mode: String = "random") -> Dictionary:
	for item: Dictionary in get_all(mode):
		if item.id == id:
			return item
	return {}

static func ids(mode: String = "random") -> Array:
	var result: Array = []
	for item: Dictionary in get_all(mode):
		result.append(item.id)
	return result

static func display_effect(id: String, mode: String = "random") -> String:
	var item = get_by_id(id, mode)
	return str(item.get("display_effect", item.get("description", id)))
