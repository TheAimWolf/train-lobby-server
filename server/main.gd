extends SceneTree

## Runs the server until it is stopped:
##   godot --headless --path . --script res://server/main.gd
## LOBBY_PORT is the UDP port, LOBBY_DATA the directory of its key and certificate.

const Identity := preload("res://server/identity.gd")
const Server := preload("res://server/server.gd")

const DEFAULT_PORT: int = 24650
## ENet waits for an encrypted socket by asking it over and over, which takes a whole core. Looking
## in this often instead costs a packet a millisecond or two and next to no computing.
const REST_US: int = 1000
## The engine gets its turn this often; it sleeps longer between turns than a packet may wait.
const ROUND_MS: int = 250

var _server: Server


func _initialize() -> void:
	var port := OS.get_environment("LOBBY_PORT").to_int()
	var directory := OS.get_environment("LOBBY_DATA")
	var identity := Identity.new()
	if not identity.open(directory if not directory.is_empty() else "res://data"):
		push_error("no usable key and certificate")
		quit(1)
		return
	_server = Server.new()
	var error := _server.start(
		port if port > 0 else DEFAULT_PORT, identity.key, identity.certificate
	)
	if error != OK:
		push_error("cannot listen: %s" % error_string(error))
		_server = null
		quit(1)
		return
	print("listening on UDP %d" % _server.port)


func _process(_delta: float) -> bool:
	if _server != null:
		var stop := Time.get_ticks_msec() + ROUND_MS
		while Time.get_ticks_msec() < stop:
			_server.serve()
			OS.delay_usec(REST_US)
	return false


func _finalize() -> void:
	if _server != null:
		_server.stop()
