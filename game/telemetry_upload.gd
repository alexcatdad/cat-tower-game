extends Node
## Sends finished playtest logs to the developer's server, one request per log, once the tester
## has said yes. It runs at launch, so a log goes out the next time the game opens, a crashed
## session's included. Logs the server took (or refused as malformed) are listed in sent.txt
## beside them and never sent again; a log that could not be sent is tried at the next launch.

const Telemetry = preload("res://game/telemetry.gd")
const GameSession = preload("res://game/session.gd")

const URL_SETTING := "cat_tower/telemetry/upload_url"
const SENT_FILE := "sent.txt"
## The server refuses bigger logs; a log this large is never sent.
const MAX_BYTES := 4 * 1024 * 1024

signal finished(sent: int)

var url := ""
var directory := Telemetry.DIRECTORY
## The file name of the log being written now, which is not finished yet.
var skip := ""


## Where a release build sends logs: in a browser, /logs on the address the game was loaded
## from (tools/playtest_host.py serves both); elsewhere the address in project settings, empty
## when none is set.
static func configured_url() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("location.origin")) + "/logs"
	return str(ProjectSettings.get_setting(URL_SETTING, ""))


## Sends every finished log not sent before, then emits finished with how many the server took.
func send_pending() -> void:
	var folder := GameSession.absolute(directory)
	var names := Telemetry.logs(directory)
	var sent := Array(FileAccess.get_file_as_string(folder.path_join(SENT_FILE)).split("\n", false))
	var count := 0
	for name in names:
		if url.is_empty() or name == skip or sent.has(name):
			continue
		var body := FileAccess.get_file_as_bytes(folder.path_join(name))
		if body.is_empty() or body.size() > MAX_BYTES:
			sent.append(name)
			continue
		var code := await _post(name, body)
		if code == 0 or code >= 500:
			break
		sent.append(name)
		if code < 300:
			count += 1
	var kept: Array[String] = []
	for name in names:
		if sent.has(name):
			kept.append(name)
	var file := FileAccess.open(folder.path_join(SENT_FILE), FileAccess.WRITE)
	if file != null:
		file.store_string("\n".join(kept))
	finished.emit(count)


## Posts one log and returns the HTTP status, or 0 when the server could not be reached.
func _post(name: String, body: PackedByteArray) -> int:
	var request := HTTPRequest.new()
	request.timeout = 30.0
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/x-ndjson", "X-Log-Name: " + name])
	if request.request_raw(url, headers, HTTPClient.METHOD_POST, body) != OK:
		request.queue_free()
		return 0
	var reply: Array = await request.request_completed
	request.queue_free()
	var result: int = reply[0]
	var code: int = reply[1]
	return code if result == HTTPRequest.RESULT_SUCCESS else 0
