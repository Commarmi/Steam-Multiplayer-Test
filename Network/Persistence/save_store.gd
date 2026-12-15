extends RefCounted
## Host-local, versioned data. Store plain Godot values, never Nodes or Resources.
const VERSION := 1
const LIMIT := 16777216
var path: String
var _sections := {}
var _recovered := false
var _blocked := false

func _init(slot: String) -> void:
	if not slot.is_valid_identifier():
		_blocked = true
		return
	path = "user://saves/" + slot + ".sav"

func put_section(key: String, data: Dictionary) -> void:
	_sections[key] = data.duplicate(true)

func section(key: String) -> Dictionary:
	return _sections.get(key, {}).duplicate(true)

func _read(file_name: String) -> Dictionary:
	var f := FileAccess.open(file_name, FileAccess.READ)
	if not f or f.get_length() <= 32 or f.get_length() > LIMIT: return {}
	var digest := f.get_buffer(32)
	var payload := f.get_buffer(f.get_length() - 32)
	if digest != _hash(payload): return {}
	var decoded = bytes_to_var(payload) # No deserialización de objetos ejecutables.
	if not decoded is Dictionary or not decoded.get("sections") is Dictionary: return {}
	for key in decoded.sections:
		if not key is String or not decoded.sections[key] is Dictionary: return {}
	return decoded

func _hash(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

func load_disk() -> bool:
	if path.is_empty(): return false
	var exists := false
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate): continue
		exists = true
		var save := _read(candidate)
		if save.is_empty(): continue
		if save.get("version") != VERSION: break
		_sections = save.sections
		_recovered = candidate != path
		_blocked = false
		return true
	_blocked = exists # Don't overwrite an incompatible or damaged save.
	return false

func commit() -> bool:
	if _blocked: return false
	var folder := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(folder) != OK: return false
	var bytes := var_to_bytes({"version": VERSION, "sections": _sections})
	if bytes.size() + 32 > LIMIT: return false
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if not f: return false
	f.store_buffer(_hash(bytes))
	f.store_buffer(bytes)
	f.flush()
	f.close()
	if _read(tmp).is_empty(): return false
	if FileAccess.file_exists(path):
		if _recovered:
			if DirAccess.remove_absolute(path) != OK: return false
		else:
			if DirAccess.rename_absolute(path, path + ".bak") != OK: return false
	if DirAccess.rename_absolute(tmp, path) != OK: return false
	_recovered = false
	return true
