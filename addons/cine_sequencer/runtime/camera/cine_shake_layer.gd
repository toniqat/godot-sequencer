@tool
class_name CineShakeLayer
extends Resource
## One wave of a noise profile or a shake pattern, on one camera axis (DESIGN_CAMERA 5).
## Position axes are metres in camera space (x right, y up, z back), rotation axes are degrees
## (x pitch, y yaw, z roll), FOV is degrees.

enum Axis { POS_X, POS_Y, POS_Z, ROT_X, ROT_Y, ROT_Z, FOV }
enum Wave { PERLIN, SINE }

@export var axis: Axis = Axis.ROT_X
@export var wave: Wave = Wave.PERLIN
## Cycles per second.
@export_range(0.0, 60.0, 0.01, "or_greater", "suffix:Hz") var frequency := 1.0
## Peak value: metres for position, degrees for rotation and FOV.
@export var amplitude := 1.0
## Sine: start of the cycle (0..1). Perlin: an offset along the noise.
@export_range(0.0, 1.0, 0.01) var phase := 0.0


static func make(axis_: Axis, frequency_: float, amplitude_: float, wave_: Wave = Wave.PERLIN,
		phase_ := 0.0) -> CineShakeLayer:
	var l := CineShakeLayer.new()
	l.axis = axis_
	l.frequency = frequency_
	l.amplitude = amplitude_
	l.wave = wave_
	l.phase = phase_
	return l


## Value at time t (seconds) in -amplitude..amplitude. seed picks the noise; same seed and time
## give the same value (a pure function of time, DESIGN_RUNTIME 4.8).
func sample(t: float, seed: int) -> float:
	var x := t * frequency + phase
	if wave == Wave.SINE:
		return sin(TAU * x) * amplitude
	return noise1(seed, x) * amplitude


## 1D gradient noise in -1..1, smooth, zero at integer x. Integer hashing only: the same on every
## platform and run.
static func noise1(seed: int, x: float) -> float:
	var i := floori(x)
	var f := x - i
	var g0 := _grad(seed, i) * f
	var g1 := _grad(seed, i + 1) * (f - 1.0)
	var u := f * f * f * (f * (f * 6.0 - 15.0) + 10.0)
	return lerpf(g0, g1, u) * 2.0


static func _grad(seed: int, i: int) -> float:
	var h := (i * 374761393 + seed * 668265263) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 32767.5 - 1.0
