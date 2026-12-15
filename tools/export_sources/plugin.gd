@tool
extends EditorPlugin
## Exports the images and sounds the game reads at runtime (`Image.load_from_file`,
## `AudioStreamWAV.load_from_file`) as the raw source files. The importer would replace them with
## engine-format textures that those calls cannot read, so every picture and sound would load as
## missing in an exported build. See docs/DEVELOPMENT.md, "Verifying exports".

const RawSources := preload("res://tools/export_sources/raw_sources_export.gd")

var _plugin: EditorExportPlugin = null


func _enter_tree() -> void:
	_plugin = RawSources.new()
	add_export_plugin(_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_plugin)
	_plugin = null
