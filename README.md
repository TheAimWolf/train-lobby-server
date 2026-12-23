# Train lobby server

Lets up to six players of a game find each other by a six-letter code, or in a list of the lobbies
that are public, and passes on what they send each other, so that nobody has to open a port at home. It knows nothing about the game: the player
who opened the lobby runs it. Written in Godot 4.7, because the game speaks Godot's ENet with DTLS.

- One UDP port, 24650, encrypted. The server makes its own key and certificate on first start and
  keeps them in `/data`; the certificate goes into the game, which then talks to no other server.
  **Losing `/data/server.key` means shipping the game again.**
- Lobbies live in memory only. A restart ends them all.
- A host can throw players out. They stay out of that lobby by a random number their game made up
  for itself, which is kept as long as the lobby.
- The log counts lobbies and connections. It holds no codes, no addresses and nothing players sent.

## Running it

On a machine with Docker, as root, from the `deploy` directory:

```sh
./setup.sh 1.0.0
```

`setup.sh` says at its top what else it can do: listening on one address only, and a user who may
update, restart and read the log of this one container over SSH and nothing else. If there is a
firewall in front, UDP 24650 has to be let through.

Later versions, whenever nobody is playing:

```sh
train-lobby-ctl update 1.0.1
```

## Working on it

```sh
godot --headless --path . --script res://tests/run.gd      # tests, over real connections
godot --headless --path . --script res://server/main.gd    # run it, key and certificate in ./data
```

`tests/probe.gd` checks a running server from outside and measures the way through it.
Publishing a GitHub release `v1.2.3` builds the image, tests it and puts it into the registry.
`server/protocol.gd` is the protocol; the game has its own copy of it.
