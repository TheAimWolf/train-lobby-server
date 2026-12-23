extends SceneTree

## Every test, over real encrypted connections on this machine:
##   godot --headless --path . --script res://tests/run.gd
## Exits with 1 if any fails.

const Budget := preload("res://server/budget.gd")
const Identity := preload("res://server/identity.gd")
const LobbyBook := preload("res://server/lobby_book.gd")
const Protocol := preload("res://server/protocol.gd")
const Server := preload("res://server/server.gd")
const TestClient := preload("res://tests/test_client.gd")

const DIRECTORY: String = "user://test_identity"
const WAIT_MS: int = 3000

var _failed: int = 0
var _checked: int = 0
var _identity: Identity
var _server: Server
var _clients: Array[TestClient] = []


func _initialize() -> void:
	_clear()
	_identity = Identity.new()
	_check(_identity.open(DIRECTORY), "an identity is made")
	var again := Identity.new()
	_check(again.open(DIRECTORY), "and read back")
	_check(
		again.certificate.save_to_string() == _identity.certificate.save_to_string(),
		"the certificate stays the same"
	)
	for method in get_method_list():
		if str(method.name).begins_with("test_"):
			print(method.name)
			_server = Server.new()
			_check(_server.start(0, _identity.key, _identity.certificate) == OK, "it listens")
			call(method.name)
			for client in _clients:
				client.close()
			_clients.clear()
			_server.stop()
	_clear()
	print("%d checks, %d failed" % [_checked, _failed])
	quit(1 if _failed > 0 else 0)


func test_the_book_gives_the_lowest_free_seat() -> void:
	var book := LobbyBook.new()
	var lobby := book.open(1, "v")
	_check(Protocol.is_code(lobby.code), "a code is made of the alphabet")
	for member in range(2, 7):
		_check(book.join(member, lobby.code, "v").seat == member, "seats fill in order")
	_check(book.join(7, lobby.code, "v").reason == Protocol.Reason.FULL, "six is full")
	book.leave(3)
	_check(book.join(8, lobby.code, "v").seat == 3, "the free seat goes first")
	_check(book.leave(1).size() == 5, "the host takes the lobby along")
	_check(book.lobbies.is_empty(), "nothing is left")
	_check(book.lobby_of(8) == null, "nor is anyone in it")


func test_the_book_refuses() -> void:
	var book := LobbyBook.new()
	book.max_lobbies = 1
	var lobby := book.open(1, "v")
	_check(book.open(1, "v") == null, "no second lobby for a host")
	_check(book.open(2, "v") == null, "no room")
	_check(book.join(2, "AAAAAA", "v").reason == Protocol.Reason.NOT_FOUND, "unknown code")
	_check(book.join(2, lobby.code, "w").reason == Protocol.Reason.VERSION, "other version")
	_check(book.join(1, lobby.code, "v").reason == Protocol.Reason.BROKEN, "already in one")


func test_a_budget_runs_out_and_fills_again() -> void:
	var budget := Budget.new(10.0, 1.0, 0)
	_check(budget.spend(10.0, 0), "all of it")
	_check(not budget.spend(1.0, 500), "half is not one")
	_check(budget.spend(1.0, 1000), "one a second")


func test_host_and_guest_find_each_other() -> void:
	var host := _join_up("v1")
	host.control(Protocol.HOST)
	var code: String = _await(host, Protocol.HOSTED).get_string_from_ascii()
	_check(Protocol.is_code(code), "the host gets a code")
	var guest := _join_up("v1")
	guest.control(Protocol.JOIN, code.to_ascii_buffer())
	_check(_await(guest, Protocol.JOINED) == PackedByteArray([2, 1, 2]), "seat 2 of 1 and 2")
	_check(_await(host, Protocol.SEAT_TAKEN) == PackedByteArray([2]), "the host hears of it")
	var third := _join_up("v1")
	third.control(Protocol.JOIN, code.to_ascii_buffer())
	_await(third, Protocol.JOINED)
	guest.relay(Protocol.EVERYONE, Protocol.CHANNEL_STATE, "hi".to_ascii_buffer())
	for other: TestClient in [host, third]:
		_check(_await(other, Protocol.RELAY) == PackedByteArray([2, 104, 105]), "stamped, whole")
	third.relay(1, Protocol.CHANNEL_RELIABLE, PackedByteArray([9]))
	_check(_await(host, Protocol.RELAY) == PackedByteArray([3, 9]), "to the host alone")
	_pump(100)
	_check(guest.take(Protocol.RELAY) == null, "and to nobody else")
	var big := PackedByteArray()
	big.resize(60000)
	big.fill(7)
	host.relay(2, Protocol.CHANNEL_BULK, big)
	_check(_await(guest, Protocol.RELAY).size() == 60001, "a large packet comes whole")
	guest.close()
	_clients.erase(guest)
	_check(_await(host, Protocol.SEAT_LEFT) == PackedByteArray([2]), "a guest leaving is told")
	host.control(Protocol.LEAVE)
	_check(
		_await(third, Protocol.CLOSED) == PackedByteArray([Protocol.Reason.HOST_LEFT]),
		"the host leaving closes it"
	)


func test_the_book_lists_what_is_public_and_the_same_version() -> void:
	var book := LobbyBook.new()
	var quiet := book.open(1, "v")
	var alone := book.open(2, "v", true)
	var full := book.open(3, "v", true)
	book.open(4, "w", true)
	for member in range(10, 15):
		book.join(member, full.code, "v")
	var shared := book.open(5, "v", true)
	book.join(20, shared.code, "v")
	_check(book.listed("v") == [shared, alone, full], "company first, the full one last")
	quiet.public = true
	_check(book.listed("v").has(quiet), "public from now on")


func test_a_public_lobby_is_found_and_joined() -> void:
	var host := _join_up("v1")
	host.control(Protocol.HOST, PackedByteArray([1]))
	var code: PackedByteArray = _await(host, Protocol.HOSTED)
	host.control(Protocol.ABOUT, "here".to_ascii_buffer())
	_pump(50)
	var guest := _join_up("v1")
	guest.control(Protocol.LIST)
	var wanted := code.duplicate()
	wanted.append_array(PackedByteArray([1, 4]))
	wanted.append_array("here".to_ascii_buffer())
	_check(_await(guest, Protocol.LISTED) == wanted, "code, one seat, what it says")
	var other := _join_up("v2")
	other.control(Protocol.LIST)
	_check(_await(other, Protocol.LISTED).is_empty(), "not for another version")
	host.control(Protocol.PUBLIC, PackedByteArray([0]))
	_pump(50)
	guest.control(Protocol.LIST)
	_check(_await(guest, Protocol.LISTED).is_empty(), "gone when it is by invitation again")
	guest.control(Protocol.JOIN, code)
	_check(_await(guest, Protocol.JOINED)[0] == 2, "looking first does not keep one out")
	guest.control(Protocol.PUBLIC, PackedByteArray([1]))
	guest.control(Protocol.KICK, PackedByteArray([1]))
	_pump(50)
	other.control(Protocol.LIST)
	_check(_await(other, Protocol.LISTED).is_empty(), "a guest has no say in it")
	_check(host.take(Protocol.CLOSED) == null, "nor can one throw the host out")


func test_the_kicked_are_told_and_stay_out() -> void:
	var host := _join_up("v")
	host.control(Protocol.HOST)
	var code: PackedByteArray = _await(host, Protocol.HOSTED)
	var one := code.duplicate()
	one.append_array("0123456789abcdef".to_ascii_buffer())
	var two := code.duplicate()
	two.append_array("fedcba9876543210".to_ascii_buffer())
	var guest := _join_up("v")
	guest.control(Protocol.JOIN, one)
	_await(guest, Protocol.JOINED)
	var friend := _join_up("v")
	friend.control(Protocol.JOIN, two)
	_await(friend, Protocol.JOINED)
	host.control(Protocol.KICK, PackedByteArray([2]))
	_check(_await(guest, Protocol.CLOSED) == PackedByteArray([Protocol.Reason.KICKED]), "told why")
	for other: TestClient in [host, friend]:
		_check(_await(other, Protocol.SEAT_LEFT) == PackedByteArray([2]), "the others hear")
	guest.relay(1, Protocol.CHANNEL_RELIABLE, PackedByteArray([9]))
	_pump(100)
	_check(host.take(Protocol.RELAY) == null, "nothing of theirs comes through any more")
	guest.control(Protocol.JOIN, one)
	_check(_await(guest, Protocol.REFUSED) == PackedByteArray([Protocol.Reason.KICKED]), "kept out")
	friend.control(Protocol.LEAVE)
	_await(host, Protocol.SEAT_LEFT)
	friend.control(Protocol.JOIN, two)
	_check(_await(friend, Protocol.JOINED)[0] == 2, "anyone else comes back")


func test_a_wrong_version_is_told_so() -> void:
	var host := _join_up("v1")
	host.control(Protocol.HOST)
	var code: PackedByteArray = _await(host, Protocol.HOSTED)
	var guest := _join_up("v2")
	guest.control(Protocol.JOIN, code)
	_check(_await(guest, Protocol.REFUSED) == PackedByteArray([Protocol.Reason.VERSION]), "refused")
	var old := _connect()
	old.hello("v1", Protocol.PROTOCOL + 1)
	_check(
		_await(old, Protocol.REFUSED) == PackedByteArray([Protocol.Reason.PROTOCOL]),
		"another protocol too"
	)


func test_codes_cannot_be_tried_at_will() -> void:
	var guest := _join_up("v")
	var last := -1
	for _i in 12:
		guest.control(Protocol.JOIN, "AAAAAA".to_ascii_buffer())
		last = _await(guest, Protocol.REFUSED)[0]
	_check(last == Protocol.Reason.TOO_MANY_TRIES, "the tries run out")


func test_nonsense_ends_the_connection() -> void:
	var rude := _connect()
	rude.control(99)
	_until(func() -> bool: return rude.gone)
	_check(rude.gone, "nothing before hello")
	var loud := _join_up("v")
	loud.relay(1, 0, PackedByteArray([1]))
	_until(func() -> bool: return loud.gone)
	_check(loud.gone, "no relaying on the control channel")
	_check(_server.connections() == 0, "both are forgotten")


func test_a_flood_ends_the_connection() -> void:
	var loud := _join_up("v")
	var chunk := PackedByteArray()
	chunk.resize(60000)
	for _i in 40:
		loud.relay(1, Protocol.CHANNEL_BULK, chunk)
	_until(func() -> bool: return loud.gone)
	_check(loud.gone, "thrown out")


func test_another_certificate_is_not_trusted() -> void:
	var crypto := Crypto.new()
	var other := crypto.generate_self_signed_certificate(
		crypto.generate_rsa(2048), "CN=%s" % Identity.NAME
	)
	var client := TestClient.new()
	_clients.append(client)
	client.open("127.0.0.1", _server.port, other)
	_pump(1000)
	_check(not client.connected, "no connection to a stranger")


func _connect() -> TestClient:
	var client := TestClient.new()
	_clients.append(client)
	client.open("127.0.0.1", _server.port, _identity.certificate)
	_until(func() -> bool: return client.connected)
	_check(client.connected, "connected")
	return client


func _join_up(version: String) -> TestClient:
	var client := _connect()
	client.hello(version)
	_await(client, Protocol.READY)
	return client


func _await(client: TestClient, opcode: int) -> PackedByteArray:
	var box: Array = [null]
	_until(
		func() -> bool:
			box[0] = client.take(opcode)
			return box[0] != null
	)
	_check(box[0] != null, "opcode %d came" % opcode)
	return box[0] if box[0] != null else PackedByteArray([0])


func _until(done: Callable) -> void:
	var stop := Time.get_ticks_msec() + WAIT_MS
	while not done.call() and Time.get_ticks_msec() < stop:
		_step()


func _pump(milliseconds: int) -> void:
	var stop := Time.get_ticks_msec() + milliseconds
	while Time.get_ticks_msec() < stop:
		_step()


func _step() -> void:
	_server.serve()
	for client in _clients:
		client.serve()
	OS.delay_usec(200)


func _check(good: bool, what: String) -> void:
	_checked += 1
	if not good:
		_failed += 1
		printerr("  FAILED: %s" % what)


func _clear() -> void:
	if not DirAccess.dir_exists_absolute(DIRECTORY):
		return
	for file in DirAccess.get_files_at(DIRECTORY):
		DirAccess.remove_absolute(DIRECTORY.path_join(file))
	DirAccess.remove_absolute(DIRECTORY)
