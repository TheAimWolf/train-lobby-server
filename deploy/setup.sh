#!/bin/sh
# Sets the lobby server up on a machine with Docker. Run once as root, from this directory:
#
#   ./setup.sh <version> [<address to listen on> [<public SSH key file>]]
#
# With a key file it also makes the user "train-lobby", who can do over SSH what train-lobby-ctl
# offers and nothing else. To take that away again: userdel -r train-lobby
set -eu

version="${1:?which version, such as 1.0.0}"
bind="${2:-0.0.0.0}"
key_file="${3:-}"
home=/opt/train-lobby-server
here="$(cd "$(dirname "$0")" && pwd)"

fail() { echo "$1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail "run this as root"
docker compose version >/dev/null 2>&1 || fail "docker compose is missing"
if ! docker ps --format '{{.Names}}' | grep -qx train-lobby-server \
  && ss -Hlun 'sport = :24650' | grep -q .; then
  fail "UDP port 24650 is taken by something else"
fi
if [ -n "$key_file" ]; then
  command -v sudo >/dev/null || fail "sudo is missing"
  [ "$(grep -c . "$key_file")" = 1 ] || fail "$key_file should hold exactly one public key"
  ssh-keygen -l -f "$key_file" >/dev/null || fail "$key_file is no public key"
fi

install -d -o root -g root -m 755 "$home"
install -d -o 10001 -g 10001 -m 700 "$home/data"
install -o root -g root -m 644 "$here/compose.yml" "$home/compose.yml"
printf 'LOBBY_VERSION=%s\nLOBBY_BIND=%s\n' "$version" "$bind" >"$home/.env"
install -o root -g root -m 755 "$here/train-lobby-ctl" /usr/local/sbin/train-lobby-ctl

if [ -n "$key_file" ]; then
  id train-lobby >/dev/null 2>&1 \
    || useradd --system --create-home --home-dir /var/lib/train-lobby --shell /bin/sh train-lobby
  install -o root -g root -m 755 "$here/train-lobby-shell" /usr/local/bin/train-lobby-shell
  install -d -o root -g root -m 755 /var/lib/train-lobby/.ssh
  printf 'restrict,command="/usr/local/bin/train-lobby-shell" %s\n' "$(cat "$key_file")" \
    >/var/lib/train-lobby/.ssh/authorized_keys
  chmod 644 /var/lib/train-lobby/.ssh/authorized_keys
  rule=/etc/sudoers.d/train-lobby
  echo 'train-lobby ALL=(root) NOPASSWD: /usr/local/sbin/train-lobby-ctl' >"$rule.new"
  chmod 440 "$rule.new"
  visudo -cf "$rule.new" >/dev/null || { rm "$rule.new"; fail "the sudo rule is not valid"; }
  mv "$rule.new" "$rule"
fi

/usr/local/sbin/train-lobby-ctl update "$version"
sleep 5
/usr/local/sbin/train-lobby-ctl status
echo
echo "The certificate that goes into the game:"
/usr/local/sbin/train-lobby-ctl certificate
