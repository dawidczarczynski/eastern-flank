extends RefCounted
## Repetition score R of a ground picture (TASK-317a): the highest peak of the normalised
## autocorrelation of a high-passed SIZE x SIZE px luminance crop at lags of LAG_MIN .. LAG_MAX px
## in any direction. R is the highest local PEAK (a lag no neighbouring lag beats: the pattern comes
## back there), not the literal maximum over the lags: any soft picture has its maximum at the
## shortest lag, only because neighbouring pixels look alike. That literal maximum is "shoulder",
## reported next to R. 1 = the pattern comes back exactly at that lag, 0 =
## nothing comes back. Pure (numbers in, numbers out); tests/unit/test_repetition_score.gd checks
## it on synthetic crops, tools/repetition_score_main.gd measures screenshots. Contrast does not
## count in R, so "rms" is given next to it.

const SIZE := 256
const LAG_MIN := 8
const LAG_MAX := 128
## Half width of the box blur taken off the crop (px): shading and field tones wider than it do not
## count as texture.
const HIGH_PASS_RADIUS := 16
## Darkest divisor of without_field_shapes().
const FLAT_MIN := 0.02
## Zero-padded transform size: lags up to SIZE do not wrap.
const N := 2 * SIZE
const BITS := 9


## {"r", "lag": Vector2i (px), "shoulder": the highest value at any lag, "rms": contrast of the
## high-passed crop} of `luma` (SIZE x SIZE luminance values, row by row).
static func score(luma: PackedFloat32Array) -> Dictionary:
	var high := high_pass(luma)
	var power := 0.0
	for v in high:
		power += v * v
	power /= high.size()
	if power < 1e-10:
		return {"r": 0.0, "lag": Vector2i.ZERO, "shoulder": 0.0, "rms": 0.0}
	var correlation := _autocorrelation(high)
	# Per overlapping pixel, so a far lag is not scored down for its smaller overlap.
	var reach := LAG_MAX + 1
	var width := 2 * reach + 1
	var values := PackedFloat32Array()
	values.resize(width * (reach + 1))
	for dy in reach + 1:
		for dx in range(-reach, reach + 1):
			var overlap := float((SIZE - absi(dx)) * (SIZE - dy))
			values[dy * width + dx + reach] = (
				correlation[dy * N + posmod(dx, N)] / (overlap * power)
			)
	var best := 0.0
	var shoulder := 0.0
	var best_lag := Vector2i.ZERO
	for dy in LAG_MAX + 1:
		for dx in range(-LAG_MAX, LAG_MAX + 1):
			var d2 := dx * dx + dy * dy
			if d2 < LAG_MIN * LAG_MIN or d2 > LAG_MAX * LAG_MAX:
				continue
			var r := values[dy * width + dx + reach]
			shoulder = maxf(shoulder, r)
			if r > best and _is_peak(values, width, reach, dx, dy):
				best = r
				best_lag = Vector2i(dx, dy)
	return {"r": best, "lag": best_lag, "shoulder": shoulder, "rms": sqrt(power)}


## Whether no neighbour beats lag (dx, dy); the autocorrelation is the same at the opposite lag.
static func _is_peak(values: PackedFloat32Array, width: int, reach: int, dx: int, dy: int) -> bool:
	var r := values[dy * width + dx + reach]
	for ny in range(dy - 1, dy + 2):
		for nx in range(dx - 1, dx + 2):
			var at := Vector2i(nx, ny) if ny >= 0 else Vector2i(-nx, -ny)
			if values[at.y * width + at.x + reach] > r:
				return false
	return true


## The SIZE x SIZE luminance (sRGB-coded, 0..1) of `image` from pixel `at` on.
static func crop(image: Image, at: Vector2i) -> PackedFloat32Array:
	var part := image.get_region(Rect2i(at, Vector2i(SIZE, SIZE)))
	part.convert(Image.FORMAT_RGB8)
	var data := part.get_data()
	var luma := PackedFloat32Array()
	luma.resize(SIZE * SIZE)
	for i in luma.size():
		var rgb := Vector3(data[i * 3], data[i * 3 + 1], data[i * 3 + 2])
		luma[i] = rgb.dot(Vector3(0.2126, 0.7152, 0.0722)) / 255.0
	return luma


## `luma` divided by the same crop of a picture without any ground pattern (`flat`): what is left is
## the ground pattern alone, without field shapes, field tones and shading. Not the R of the
## picture itself: report it only next to the undivided score.
static func without_field_shapes(
	luma: PackedFloat32Array, flat: PackedFloat32Array
) -> PackedFloat32Array:
	var out := luma.duplicate()
	for i in out.size():
		out[i] /= maxf(flat[i], FLAT_MIN)
	return out


## `luma` minus its box blur, mean 0.
static func high_pass(luma: PackedFloat32Array) -> PackedFloat32Array:
	var blurred := _box(_box(luma, 1, SIZE), SIZE, 1)
	var out := PackedFloat32Array()
	out.resize(luma.size())
	var sum := 0.0
	for i in luma.size():
		out[i] = luma[i] - blurred[i]
		sum += out[i]
	var mean := sum / out.size()
	for i in out.size():
		out[i] -= mean
	return out


## Box blur along the pixels `step` apart, line by line (`line_step` between lines).
static func _box(values: PackedFloat32Array, step: int, line_step: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(values.size())
	for line in SIZE:
		var base := line * line_step
		var sum := 0.0
		for k in HIGH_PASS_RADIUS:
			sum += values[base + k * step]
		var from := 0
		var to := HIGH_PASS_RADIUS - 1
		for k in SIZE:
			if to < SIZE - 1:
				to += 1
				sum += values[base + to * step]
			if k - from > HIGH_PASS_RADIUS:
				sum -= values[base + from * step]
				from += 1
			out[base + k * step] = sum / (to - from + 1)
	return out


## Sums of v(p) v(p + lag) by lag (row = dy 0 .. LAG_MAX + 1, column = dx mod N), through the power
## spectrum. The transform of real values is symmetric, so only half of the columns are computed.
static func _autocorrelation(values: PackedFloat32Array) -> PackedFloat64Array:
	var twiddle_re := PackedFloat64Array()
	var twiddle_im := PackedFloat64Array()
	for k in N / 2:
		twiddle_re.append(cos(TAU * k / N))
		twiddle_im.append(-sin(TAU * k / N))
	var order := PackedInt32Array()
	for i in N:
		var reversed := 0
		for b in BITS:
			reversed |= ((i >> b) & 1) << (BITS - 1 - b)
		order.append(reversed)
	var re := PackedFloat64Array()
	re.resize(N * N)
	var im := re.duplicate()
	var zero := PackedFloat64Array()
	zero.resize(N)
	for y in SIZE:
		var line_re := zero.duplicate()
		var line_im := zero.duplicate()
		for x in SIZE:
			line_re[order[x]] = values[y * SIZE + x]
		_fft(line_re, line_im, twiddle_re, twiddle_im)
		for x in N / 2 + 1:
			re[y * N + x] = line_re[x]
			im[y * N + x] = line_im[x]
	for x in N / 2 + 1:
		var line_re := zero.duplicate()
		var line_im := zero.duplicate()
		for y in SIZE:
			line_re[order[y]] = re[y * N + x]
			line_im[order[y]] = im[y * N + x]
		_fft(line_re, line_im, twiddle_re, twiddle_im)
		var power_re := zero.duplicate()
		var power_im := zero.duplicate()
		for y in N:
			power_re[order[y]] = line_re[y] * line_re[y] + line_im[y] * line_im[y]
		_fft(power_re, power_im, twiddle_re, twiddle_im)
		for y in LAG_MAX + 2:
			re[y * N + x] = power_re[y]
			im[y * N + x] = power_im[y]
	for y in LAG_MAX + 2:
		var line_re := zero.duplicate()
		var line_im := zero.duplicate()
		for x in N:
			var mirrored := x > N / 2
			var at := y * N + (N - x if mirrored else x)
			line_re[order[x]] = re[at]
			line_im[order[x]] = -im[at] if mirrored else im[at]
		_fft(line_re, line_im, twiddle_re, twiddle_im)
		for x in N:
			re[y * N + x] = line_re[x] / (N * N)
	return re


## In-place radix-2 transform of one line whose input is already in bit-reversed order. The power
## spectrum is real and even, so the same (forward) transform also serves as the inverse.
static func _fft(
	re: PackedFloat64Array,
	im: PackedFloat64Array,
	twiddle_re: PackedFloat64Array,
	twiddle_im: PackedFloat64Array
) -> void:
	var half := 1
	while half < N:
		var stride := N / (2 * half)
		for start in range(0, N, 2 * half):
			for k in half:
				var a := start + k
				var b := a + half
				var wr := twiddle_re[k * stride]
				var wi := twiddle_im[k * stride]
				var tr := re[b] * wr - im[b] * wi
				var ti := re[b] * wi + im[b] * wr
				re[b] = re[a] - tr
				im[b] = im[a] - ti
				re[a] += tr
				im[a] += ti
		half *= 2
