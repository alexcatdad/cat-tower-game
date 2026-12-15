extends SceneTree

# Compile every project script in one engine process. Loading a GDScript runs
# the same parser, analyzer and compiler as `--check-only --script FILE`, and
# resolves its preloads, so one start-up replaces one process per file.
const ROOTS: PackedStringArray = [
	"res://definitions", "res://game", "res://sim", "res://tests", "res://tools"
]


func _initialize() -> void:
	var scripts := PackedStringArray()
	for root in ROOTS:
		_collect(root, scripts)
	var failed := PackedStringArray()
	for path in scripts:
		var script := ResourceLoader.load(path, "Script") as Script
		if script == null or not script.can_instantiate():
			failed.append(path)
	if scripts.is_empty():
		printerr("lint: no scripts found")
		quit(1)
		return
	for path in failed:
		printerr("lint: %s failed to compile" % path)
	quit(1 if not failed.is_empty() else 0)


func _collect(directory: String, scripts: PackedStringArray) -> void:
	if not DirAccess.dir_exists_absolute(directory):
		return
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() == "gd":
			scripts.append(directory.path_join(file))
	for child in DirAccess.get_directories_at(directory):
		if not child.begins_with("."):
			_collect(directory.path_join(child), scripts)
