extends RefCounted

## What travels between a game and this server. Every packet starts with its opcode. The server
## reads only these; what players send each other (RELAY) passes through unread.
##
## The game keeps a copy of these numbers: whoever changes one raises PROTOCOL.

enum Reason { NONE, PROTOCOL, NOT_FOUND, FULL, VERSION, TOO_MANY_TRIES, NO_ROOM, HOST_LEFT, BROKEN }

const PROTOCOL: int = 1

## Channels, one ENet channel each. The control channel is between a game and the server alone,
## the others carry relayed packets and are passed on as they came in.
const CHANNEL_CONTROL: int = 0
const CHANNEL_RELIABLE: int = 1
const CHANNEL_STATE: int = 2
const CHANNEL_VOICE: int = 3
const CHANNEL_BULK: int = 4
const CHANNELS: int = 5
const RELIABLE_CHANNELS: Array[int] = [CHANNEL_CONTROL, CHANNEL_RELIABLE, CHANNEL_BULK]

## Game to server.
const HELLO: int = 1  ## u8 protocol, then the game's version as text
const HOST: int = 2
const JOIN: int = 3  ## the code as text
const LEAVE: int = 4
## Server to game.
const READY: int = 16
const HOSTED: int = 17  ## the code as text
const JOINED: int = 18  ## u8 own seat, then the seats taken, one byte each
const REFUSED: int = 19  ## u8 Reason
const SEAT_TAKEN: int = 20  ## u8 seat
const SEAT_LEFT: int = 21  ## u8 seat
const CLOSED: int = 22  ## u8 Reason
## Both ways: u8 seat it goes to (EVERYONE: all others) or comes from, then the payload.
const RELAY: int = 32

const EVERYONE: int = 0
const HOST_SEAT: int = 1
const SEATS: int = 6

const VERSION_MAX_BYTES: int = 64
## Letters and digits that cannot be mistaken for each other when read out.
const CODE_ALPHABET: String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LENGTH: int = 6


static func packet(opcode: int, body: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var bytes := PackedByteArray([opcode])
	bytes.append_array(body)
	return bytes


static func is_code(text: String) -> bool:
	if text.length() != CODE_LENGTH:
		return false
	for letter in text:
		if not CODE_ALPHABET.contains(letter):
			return false
	return true
