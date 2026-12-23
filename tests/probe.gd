extends SceneTree

## Checks a running server from outside: opens a lobby, joins it, sends something through and
## measures how long it takes there and back.
##   PROBE_ADDRESS, PROBE_PORT and PROBE_CERTIFICATE (a file) say where.

const Protocol := preload("res://server/protocol.gd")
const TestClient := preload("res://tests/test_client.gd")

const WAIT_MS: int = 5000
const ROUNDS: int = 50

var _clients: Array[TestClient] = []


func _initialize() -> void:
	var certificate := X509Certificate.new()
	if certificate.load(OS.get_environment("PROBE_CERTIFICATE")) != OK:
		_give_up("no certificate")
		return
	for _i in 2:
		var client := TestClient.new()
		_clients.append(client)
		client.open(
			OS.get_environment("PROBE_ADDRESS"),
			OS.get_environment("PROBE_PORT").to_int(),
			certificate
		)
		if not _until(func() -> bool: return client.connected):
			_give_up("no connection")
			return
		client.hello("probe")
	var host := _clients[0]
	var guest := _clients[1]
	host.control(Protocol.HOST)
	var code: PackedByteArray = _await(host, Protocol.HOSTED)
	guest.control(Protocol.JOIN, code)
	if _await(guest, Protocol.JOINED).is_empty():
		_give_up("could not join")
		return
	var times := PackedFloat64Array()
	for i in ROUNDS:
		var started := Time.get_ticks_usec()
		host.relay(2, Protocol.CHANNEL_STATE, PackedByteArray([i]))
		_await(guest, Protocol.RELAY)
		guest.relay(1, Protocol.CHANNEL_STATE, PackedByteArray([i]))
		_await(host, Protocol.RELAY)
		times.append((Time.get_ticks_usec() - started) / 1000.0)
	times.sort()
	print(
		(
			"ok: there and back through the server in %.1f ms, at worst %.1f ms"
			% [times[ROUNDS / 2], times[-1]]
		)
	)
	for client in _clients:
		client.close()
	quit(0)


func _give_up(why: String) -> void:
	printerr("failed: %s" % why)
	quit(1)


func _await(client: TestClient, opcode: int) -> PackedByteArray:
	var box: Array = [null]
	_until(
		func() -> bool:
			box[0] = client.take(opcode)
			return box[0] != null
	)
	return box[0] if box[0] != null else PackedByteArray()


func _until(done: Callable) -> bool:
	var stop := Time.get_ticks_msec() + WAIT_MS
	while not done.call():
		if Time.get_ticks_msec() > stop:
			return false
		for client in _clients:
			client.serve()
		OS.delay_usec(200)
	return true
