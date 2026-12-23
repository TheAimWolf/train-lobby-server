extends RefCounted

## How much one connection may still send: a bucket that fills at `rate` per second up to `size`.

var _rate: float
var _size: float
var _left: float
var _at_ms: int


func _init(size: float, rate: float, now_ms: int) -> void:
	_size = size
	_rate = rate
	_left = size
	_at_ms = now_ms


## Takes this much out; false if it is not there.
func spend(amount: float, now_ms: int) -> bool:
	_left = minf(_left + (now_ms - _at_ms) * 0.001 * _rate, _size)
	_at_ms = now_ms
	if amount > _left:
		return false
	_left -= amount
	return true
