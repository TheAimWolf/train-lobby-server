extends RefCounted

## Who is in which lobby. No network in here: it answers what a request leads to, the server sends
## it. Members are named by whatever number the server gives a connection.

const Protocol := preload("res://server/protocol.gd")


class Lobby:
	extends RefCounted
	var code: String = ""
	var version: String = ""
	## Seat (1..SEATS) -> member. The host has seat 1.
	var seats: Dictionary = {}

	func free_seat() -> int:
		for seat in range(1, Protocol.SEATS + 1):
			if not seats.has(seat):
				return seat
		return -1


class Joined:
	extends RefCounted
	var reason: int = Protocol.Reason.NONE
	var lobby: Lobby
	var seat: int = -1


var max_lobbies: int = 200
var lobbies: Dictionary = {}
## member -> [Lobby, seat]
var _where: Dictionary = {}
var _crypto: Crypto = Crypto.new()


## A new lobby with this member as its host, or null if the server is full or they are in one.
func open(member: int, version: String) -> Lobby:
	if _where.has(member) or lobbies.size() >= max_lobbies:
		return null
	var lobby := Lobby.new()
	lobby.version = version
	lobby.code = _new_code()
	lobby.seats[Protocol.HOST_SEAT] = member
	lobbies[lobby.code] = lobby
	_where[member] = [lobby, Protocol.HOST_SEAT]
	return lobby


func join(member: int, code: String, version: String) -> Joined:
	var result := Joined.new()
	var lobby: Lobby = lobbies.get(code)
	if _where.has(member):
		result.reason = Protocol.Reason.BROKEN
	elif lobby == null:
		result.reason = Protocol.Reason.NOT_FOUND
	elif lobby.version != version:
		result.reason = Protocol.Reason.VERSION
	elif lobby.free_seat() < 0:
		result.reason = Protocol.Reason.FULL
	if result.reason != Protocol.Reason.NONE:
		return result
	result.lobby = lobby
	result.seat = lobby.free_seat()
	lobby.seats[result.seat] = member
	_where[member] = [lobby, result.seat]
	return result


func lobby_of(member: int) -> Lobby:
	return _where[member][0] if _where.has(member) else null


func seat_of(member: int) -> int:
	return _where[member][1] if _where.has(member) else -1


## Takes a member out of their lobby. With the host the whole lobby goes: the members still in it
## are returned, already out of it.
func leave(member: int) -> Array[int]:
	var orphans: Array[int] = []
	if not _where.has(member):
		return orphans
	var lobby: Lobby = _where[member][0]
	var seat: int = _where[member][1]
	_where.erase(member)
	lobby.seats.erase(seat)
	if seat != Protocol.HOST_SEAT:
		return orphans
	lobbies.erase(lobby.code)
	for other: int in lobby.seats.values():
		_where.erase(other)
		orphans.append(other)
	return orphans


## Unguessable, unlike a random number generator's. 32 letters divide a byte evenly.
func _new_code() -> String:
	while true:
		var code := ""
		for byte in _crypto.generate_random_bytes(Protocol.CODE_LENGTH):
			code += Protocol.CODE_ALPHABET[byte % Protocol.CODE_ALPHABET.length()]
		if not lobbies.has(code):
			return code
	return ""
