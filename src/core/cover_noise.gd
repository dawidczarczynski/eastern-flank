class_name CoverNoise
extends RefCounted
## The noise that makes the outline of a wood ragged instead of following the land-cover cells
## (TASK-108g; TASK-291: moved here from CoverLook, which delegates to it, because the rules ask
## where the trees stand): two octaves of value noise over integer hashes, no random numbers. The
## GPU twin is assets/shaders/ (tests/unit/test_cover_look.gd compares the constants).

## Noise lattice spacings in raster cells (coarse and fine octave) and their amplitudes.
const CELLS := 2.5
const FINE_CELLS := 0.9
const AMPLITUDE := 0.6
const FINE_AMPLITUDE := 0.3
const SALT := 0x108A
const FINE_SALT := 0x108B


## Edge noise in [-(A + a) / 2, (A + a) / 2] at world (x, z) (A, a: the two amplitudes) of a raster
## with cells `cell` world units wide.
static func at(x: float, z: float, cell: float) -> float:
	var coarse := _value(x, z, cell * CELLS, SALT)
	var fine := _value(x, z, cell * FINE_CELLS, FINE_SALT)
	return (coarse - 0.5) * AMPLITUDE + (fine - 0.5) * FINE_AMPLITUDE


## Value noise in [0, 1): integer-hashed lattice values of spacing `spacing`, smoothly
## interpolated.
static func _value(x: float, z: float, spacing: float, salt: int) -> float:
	var u := x / spacing
	var v := z / spacing
	var i := floori(u)
	var j := floori(v)
	var fu := u - i
	var fv := v - j
	fu = fu * fu * (3.0 - 2.0 * fu)
	fv = fv * fv * (3.0 - 2.0 * fv)
	var a := lerpf(_lattice(i, j, salt), _lattice(i + 1, j, salt), fu)
	var b := lerpf(_lattice(i, j + 1, salt), _lattice(i + 1, j + 1, salt), fu)
	return lerpf(a, b, fv)


## Unit hash [0, 1) of a lattice point.
static func _lattice(i: int, j: int, salt: int) -> float:
	return float(CellHash.of(salt, Vector2i(i, j), SALT) & 0xFFFFFF) / 16777216.0
