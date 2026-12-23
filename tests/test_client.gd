extends RefCounted

## A game as far as the server can tell, for the tests and for checking a running server.

const Identity := preload("res://server/identity.gd")
const Protocol := preload("res://server/protocol.gd")

var connected: bool = false
var gone: bool = false
## [channel, bytes] of everything received, oldest first.
var received: Array = []

var _connection: ENetConnection = ENetConnection.new()
var _peer: ENetPacketPeer


func open(address: String, port: int, certificate: X509Certificate) -> void:
	_connection.create_host(1, Protocol.CHANNELS)
	_connection.dtls_client_setup(Identity.NAME, TLSOptions.client(certificate, Identity.NAME))
	_peer = _connection.connect_to_host(address, port, Protocol.CHANNELS)


func serve() -> void:
	var event := _connection.service(0)
	while event[0] != ENetConnection.EVENT_NONE and event[0] != ENetConnection.EVENT_ERROR:
		match event[0]:
			ENetConnection.EVENT_CONNECT:
				connected = true
			ENetConnection.EVENT_DISCONNECT:
				gone = true
			ENetConnection.EVENT_RECEIVE:
				received.append([event[3], (event[1] as ENetPacketPeer).get_packet()])
		event = _connection.service(0)
	_connection.flush()


func control(opcode: int, body: PackedByteArray = PackedByteArray()) -> void:
	_peer.send(0, Protocol.packet(opcode, body), ENetPacketPeer.FLAG_RELIABLE)


func hello(version: String, protocol: int = Protocol.PROTOCOL) -> void:
	var body := PackedByteArray([protocol])
	body.append_array(version.to_ascii_buffer())
	control(Protocol.HELLO, body)


func relay(target: int, channel: int, payload: PackedByteArray) -> void:
	var bytes := PackedByteArray([Protocol.RELAY, target])
	bytes.append_array(payload)
	_peer.send(channel, bytes, ENetPacketPeer.FLAG_RELIABLE)


func close() -> void:
	if _peer.is_active():
		_peer.peer_disconnect_now()
	_connection.destroy()


## The body of the first packet with this opcode, taken out; null if none came.
func take(opcode: int) -> Variant:
	for i in received.size():
		var bytes: PackedByteArray = received[i][1]
		if bytes[0] == opcode:
			received.remove_at(i)
			return bytes.slice(1)
	return null
