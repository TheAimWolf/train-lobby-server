extends RefCounted

## The network side: takes connections, answers requests with the LobbyBook, passes relayed packets
## on. Nothing a player sends is kept or logged, nor is any address.

const Budget := preload("res://server/budget.gd")
const LobbyBook := preload("res://server/lobby_book.gd")
const Protocol := preload("res://server/protocol.gd")

const MAX_CONNECTIONS: int = 512
## Several players can share one address behind a router.
const MAX_PER_ADDRESS: int = 24
## A connection that has not said hello by then is dropped.
const HELLO_MS: int = 5000
## Silence this long ends a connection (ENet's own minimum and maximum).
const TIMEOUT_MIN_MS: int = 5000
const TIMEOUT_MAX_MS: int = 10000
const TIMEOUT_TRIES: int = 32
const THROTTLE_INTERVAL_MS: int = 5000
const MAX_CONTROL_BYTES: int = 128
const MAX_RELAY_BYTES: int = 65536
## Codes one connection may try: a handful at once, then one every ten seconds.
const TRIES: float = 8.0
const TRIES_PER_S: float = 0.1
## Looks at the public list.
const LOOKS: float = 8.0
const LOOKS_PER_S: float = 1.0
## The host sends the plan of the line to who joins, up to a few megabytes at once.
const HOST_BURST: float = 24.0 * 1024 * 1024
const HOST_RATE: float = 2.0 * 1024 * 1024
const GUEST_BURST: float = 1024.0 * 1024
const GUEST_RATE: float = 128.0 * 1024


class Client:
	extends RefCounted
	var id: int = 0
	var peer: ENetPacketPeer
	var address: String = ""
	var since_ms: int = 0
	var version: String = ""
	var greeted: bool = false
	var tries: Budget
	var looks: Budget
	var traffic: Budget


var book: LobbyBook = LobbyBook.new()
var port: int = 0

var _connection: ENetConnection
var _clients: Dictionary = {}
var _by_id: Dictionary = {}
var _next_id: int = 1


func start(bind_port: int, key: CryptoKey, certificate: X509Certificate) -> Error:
	_connection = ENetConnection.new()
	var error := _connection.create_host_bound("*", bind_port, MAX_CONNECTIONS, Protocol.CHANNELS)
	if error == OK:
		error = _connection.dtls_server_setup(TLSOptions.server(key, certificate))
	if error == OK:
		port = _connection.get_local_port()
	return error


func stop() -> void:
	for client: Client in _clients.values():
		client.peer.peer_disconnect_now()
	_connection.destroy()


## Deals with everything that came in since the last call.
func serve() -> void:
	var event := _connection.service(0)
	while event[0] != ENetConnection.EVENT_NONE:
		if event[0] == ENetConnection.EVENT_ERROR:
			break
		var peer: ENetPacketPeer = event[1]
		match event[0]:
			ENetConnection.EVENT_CONNECT:
				_welcome(peer)
			ENetConnection.EVENT_DISCONNECT:
				_forget(peer)
			ENetConnection.EVENT_RECEIVE:
				_read(peer, event[3])
		event = _connection.service(0)
	_drop_silent()
	_connection.flush()


func connections() -> int:
	return _clients.size()


func _welcome(peer: ENetPacketPeer) -> void:
	var client := Client.new()
	client.peer = peer
	client.address = peer.get_remote_address()
	client.since_ms = Time.get_ticks_msec()
	var sharing := 0
	for other: Client in _clients.values():
		if other.address == client.address:
			sharing += 1
	if sharing >= MAX_PER_ADDRESS:
		peer.peer_disconnect_now()
		return
	client.id = _next_id
	_next_id += 1
	client.tries = Budget.new(TRIES, TRIES_PER_S, client.since_ms)
	client.looks = Budget.new(LOOKS, LOOKS_PER_S, client.since_ms)
	client.traffic = Budget.new(GUEST_BURST, GUEST_RATE, client.since_ms)
	peer.set_timeout(TIMEOUT_TRIES, TIMEOUT_MIN_MS, TIMEOUT_MAX_MS)
	# ENet drops unreliable packets of its own accord once a line gets slower. Never ease off.
	peer.throttle_configure(THROTTLE_INTERVAL_MS, ENetPacketPeer.PACKET_THROTTLE_SCALE, 0)
	_clients[peer] = client
	_by_id[client.id] = client


func _forget(peer: ENetPacketPeer) -> void:
	var client: Client = _clients.get(peer)
	if client == null:
		return
	_leave(client)
	_clients.erase(peer)
	_by_id.erase(client.id)


func _drop_silent() -> void:
	var now := Time.get_ticks_msec()
	for client: Client in _clients.values():
		if not client.greeted and now - client.since_ms > HELLO_MS:
			_throw_out(client)


func _throw_out(client: Client) -> void:
	var peer := client.peer
	_forget(peer)
	peer.peer_disconnect_now()


func _read(peer: ENetPacketPeer, channel: int) -> void:
	var bytes := peer.get_packet()
	var client: Client = _clients.get(peer)
	if client == null:
		return
	if bytes.is_empty() or not client.traffic.spend(bytes.size(), Time.get_ticks_msec()):
		_throw_out(client)
		return
	if channel == Protocol.CHANNEL_CONTROL:
		if bytes.size() > MAX_CONTROL_BYTES:
			_throw_out(client)
		else:
			_control(client, bytes[0], bytes.slice(1))
	elif bytes[0] == Protocol.RELAY and bytes.size() <= MAX_RELAY_BYTES:
		_relay(client, bytes, channel)
	else:
		_throw_out(client)


func _control(client: Client, opcode: int, body: PackedByteArray) -> void:
	if not client.greeted:
		if opcode != Protocol.HELLO or body.size() < 2:
			_throw_out(client)
		elif body[0] != Protocol.PROTOCOL:
			_refuse(client, Protocol.Reason.PROTOCOL)
		elif body.size() - 1 > Protocol.VERSION_MAX_BYTES:
			_throw_out(client)
		else:
			client.greeted = true
			client.version = body.slice(1).get_string_from_ascii()
			_send(client, Protocol.READY)
		return
	match opcode:
		Protocol.HOST:
			var lobby := book.open(client.id, client.version, _yes(body))
			if lobby == null:
				_refuse(client, Protocol.Reason.NO_ROOM)
				return
			client.traffic = Budget.new(HOST_BURST, HOST_RATE, Time.get_ticks_msec())
			_send(client, Protocol.HOSTED, lobby.code.to_ascii_buffer())
			_log("lobby opened")
		Protocol.JOIN:
			_join(client, body)
		Protocol.LEAVE:
			_leave(client)
		Protocol.LIST:
			_list(client)
		Protocol.PUBLIC, Protocol.ABOUT, Protocol.KICK:
			_host_asks(client, opcode, body)
		_:
			_throw_out(client)


## What only a host may ask for. From anyone else it is late, not rude: their lobby may just have
## closed.
func _host_asks(client: Client, opcode: int, body: PackedByteArray) -> void:
	var lobby := book.hosted_by(client.id)
	if lobby == null:
		return
	match opcode:
		Protocol.PUBLIC:
			lobby.public = _yes(body)
		Protocol.ABOUT:
			lobby.about = body.slice(0, Protocol.ABOUT_MAX_BYTES)
		Protocol.KICK:
			var id := book.ban(client.id, body[0]) if not body.is_empty() else -1
			if id >= 0:
				var kicked: Client = _by_id[id]
				_leave(kicked)
				_send(kicked, Protocol.CLOSED, PackedByteArray([Protocol.Reason.KICKED]))


func _list(client: Client) -> void:
	if not client.looks.spend(1.0, Time.get_ticks_msec()):
		return
	var bytes := PackedByteArray()
	for lobby in book.listed(client.version):
		bytes.append_array(lobby.code.to_ascii_buffer())
		bytes.append(lobby.seats.size())
		bytes.append(lobby.about.size())
		bytes.append_array(lobby.about)
	_send(client, Protocol.LISTED, bytes)


static func _yes(body: PackedByteArray) -> bool:
	return not body.is_empty() and body[0] == 1


func _join(client: Client, body: PackedByteArray) -> void:
	if not client.tries.spend(1.0, Time.get_ticks_msec()):
		_refuse(client, Protocol.Reason.TOO_MANY_TRIES)
		return
	var code := body.slice(0, Protocol.CODE_LENGTH).get_string_from_ascii()
	var token := body.slice(Protocol.CODE_LENGTH, Protocol.CODE_LENGTH + Protocol.TOKEN_BYTES)
	var joined := book.join(client.id, code, client.version, token)
	if joined.reason != Protocol.Reason.NONE:
		_refuse(client, joined.reason)
		return
	var seats := PackedByteArray([joined.seat])
	for seat: int in joined.lobby.seats:
		seats.append(seat)
	_send(client, Protocol.JOINED, seats)
	_tell_others(client, joined.lobby, Protocol.SEAT_TAKEN, joined.seat)
	_log("player joined")


func _leave(client: Client) -> void:
	var lobby := book.lobby_of(client.id)
	if lobby == null:
		return
	var seat := book.seat_of(client.id)
	var orphans := book.leave(client.id)
	client.traffic = Budget.new(GUEST_BURST, GUEST_RATE, Time.get_ticks_msec())
	for id in orphans:
		_send(_by_id[id], Protocol.CLOSED, PackedByteArray([Protocol.Reason.HOST_LEFT]))
	if seat == Protocol.HOST_SEAT:
		_log("lobby closed")
	else:
		_tell_others(client, lobby, Protocol.SEAT_LEFT, seat)
		_log("player left")


func _tell_others(client: Client, lobby: LobbyBook.Lobby, opcode: int, seat: int) -> void:
	for id: int in lobby.seats.values():
		if id != client.id:
			_send(_by_id[id], opcode, PackedByteArray([seat]))


func _relay(client: Client, bytes: PackedByteArray, channel: int) -> void:
	var lobby := book.lobby_of(client.id)
	# Packets on their way when a lobby closes are nobody's fault.
	if lobby == null or bytes.size() < 2:
		return
	var target := bytes[1]
	bytes[1] = book.seat_of(client.id)
	var flags := ENetPacketPeer.FLAG_RELIABLE if Protocol.RELIABLE_CHANNELS.has(channel) else 0
	for seat: int in lobby.seats:
		var id: int = lobby.seats[seat]
		if id == client.id or (target != Protocol.EVERYONE and target != seat):
			continue
		var other: Client = _by_id[id]
		if other.peer.get_state() == ENetPacketPeer.STATE_CONNECTED:
			other.peer.send(channel, bytes, flags)


func _refuse(client: Client, reason: int) -> void:
	_send(client, Protocol.REFUSED, PackedByteArray([reason]))


func _send(client: Client, opcode: int, body: PackedByteArray = PackedByteArray()) -> void:
	# Someone else in the lobby may have gone in this same moment.
	if client.peer.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return
	client.peer.send(
		Protocol.CHANNEL_CONTROL, Protocol.packet(opcode, body), ENetPacketPeer.FLAG_RELIABLE
	)


func _log(what: String) -> void:
	print("%s (%d lobbies, %d connections)" % [what, book.lobbies.size(), _clients.size()])
