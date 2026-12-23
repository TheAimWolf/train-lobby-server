extends RefCounted

## What travels between a game and this server. Every packet starts with its opcode. The server
## reads only these; what players send each other (RELAY) passes through unread.
##
## The game keeps a copy of these numbers: whoever changes one raises PROTOCOL. Adding to them does
## not: games made before go on as they did.

enum Reason {
	NONE,
	PROTOCOL,
	NOT_FOUND,
	FULL,
	VERSION,
	TOO_MANY_TRIES,
	NO_ROOM,
	HOST_LEFT,
	BROKEN,
	KICKED,
}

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
const HOST: int = 2  ## u8 whether it is public (nothing: it is not)
const JOIN: int = 3  ## the code as text, then the TOKEN_BYTES this player is known by
const LEAVE: int = 4
const LIST: int = 5  ## the public lobbies of the same version, please
const PUBLIC: int = 6  ## host only: u8 whether the lobby is public from now on
const ABOUT: int = 7  ## host only: what the list says about the lobby, unread by the server
const KICK: int = 8  ## host only: u8 seat; whoever it is cannot come back into this lobby
## Server to game.
const READY: int = 16
const HOSTED: int = 17  ## the code as text
const JOINED: int = 18  ## u8 own seat, then the seats taken, one byte each
const REFUSED: int = 19  ## u8 Reason
const SEAT_TAKEN: int = 20  ## u8 seat
const SEAT_LEFT: int = 21  ## u8 seat
const CLOSED: int = 22  ## u8 Reason
## Per lobby: its code, u8 seats taken, u8 length of its ABOUT, that ABOUT.
const LISTED: int = 23
## Both ways: u8 seat it goes to (EVERYONE: all others) or comes from, then the payload.
const RELAY: int = 32

const EVERYONE: int = 0
const HOST_SEAT: int = 1
const SEATS: int = 6

const VERSION_MAX_BYTES: int = 64
const TOKEN_BYTES: int = 16
const ABOUT_MAX_BYTES: int = 48
## No more than this many lobbies in one answer to LIST.
const LISTED_MAX: int = 60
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
