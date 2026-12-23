extends RefCounted

## The server's key and certificate. Made once and kept: the certificate goes into the game, which
## then talks to no one else. Losing the key means shipping the game again.

const KEY_FILE: String = "server.key"
const CERTIFICATE_FILE: String = "server.crt"
## The name in the certificate. The game asks for exactly this, whatever address it connects to.
const NAME: String = "train-lobby-server"
const KEY_BITS: int = 2048
const VALID_FROM: String = "20250101000000"
const VALID_TO: String = "20551231235959"

var key: CryptoKey
var certificate: X509Certificate


## Reads the identity in this directory, or makes one there. False if neither works.
func open(directory: String) -> bool:
	var key_path := directory.path_join(KEY_FILE)
	var certificate_path := directory.path_join(CERTIFICATE_FILE)
	key = CryptoKey.new()
	certificate = X509Certificate.new()
	if FileAccess.file_exists(key_path) and FileAccess.file_exists(certificate_path):
		return key.load(key_path) == OK and certificate.load(certificate_path) == OK
	if FileAccess.file_exists(key_path) or FileAccess.file_exists(certificate_path):
		push_error("only one of %s and %s is there" % [KEY_FILE, CERTIFICATE_FILE])
		return false
	DirAccess.make_dir_recursive_absolute(directory)
	var crypto := Crypto.new()
	key = crypto.generate_rsa(KEY_BITS)
	certificate = crypto.generate_self_signed_certificate(key, "CN=%s" % NAME, VALID_FROM, VALID_TO)
	if key.save(key_path) != OK or certificate.save(certificate_path) != OK:
		return false
	FileAccess.set_unix_permissions(
		key_path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
	)
	return true
