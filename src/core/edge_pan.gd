class_name EdgePan
extends RefCounted
## Edge scrolling (as in strategy / MOBA games), pure. Three places scroll the view:
##  * the window's own border (OUTER px, outside the panels, below the tool bar): at once,
##    full speed — push the pointer against the screen edge, as in League of Legends;
##  * just past the window (OVERSHOOT px: the taskbar under a maximised window, a screen
##    edge in windowed mode, a drag held outside): the same, while the window has focus;
##  * the farm view's own edges next to the panels (INNER px): after a short dwell, so a
##    pointer only crossing to a panel doesn't scroll, faster closer to the edge.
## The speed eases towards its target (no jerk when scrolling starts or stops).

const OUTER := 12.0           ## px: the window's border band (the panels start 12 px in)
const INNER := 32.0           ## px: the farm view's edge band next to the panels
const OVERSHOOT := 160.0      ## px beyond the window still counted (window focused)
const MAX_SPEED := 1300.0     ## screen px per second at full strength
const SMOOTH := 0.12          ## s: time constant of the speed easing
const DWELL := 0.18           ## s the pointer must rest in the inner band first


static func window_direction(p: Vector2, size: Vector2, band: float = OUTER, overshoot: float = OVERSHOOT) -> Vector2:
	## Full-speed direction (each axis -1, 0 or 1; diagonals normalised) for a pointer within
	## `band` of the window's border or beyond it by at most `overshoot` (p in window
	## coordinates, size the window's size). Zero elsewhere.
	if size.x <= 0.0 or size.y <= 0.0:
		return Vector2.ZERO
	if p.x < -overshoot or p.y < -overshoot or p.x > size.x + overshoot or p.y > size.y + overshoot:
		return Vector2.ZERO
	var d := Vector2.ZERO
	if p.x < band:
		d.x = -1.0
	elif p.x >= size.x - band:
		d.x = 1.0
	if p.y < band:
		d.y = -1.0
	elif p.y >= size.y - band:
		d.y = 1.0
	return d.normalized() if d.x != 0.0 and d.y != 0.0 else d


static func direction(p: Vector2, view: Rect2, margin: float = INNER) -> Vector2:
	## Inner band: direction and strength (each axis -1..1) for a pointer at p inside the
	## view rect; zero away from the edges and outside the view. Stronger towards the edge.
	if margin <= 0.0 or not view.has_point(p):
		return Vector2.ZERO
	var d := Vector2.ZERO
	var l := p.x - view.position.x
	var r := view.end.x - p.x
	var t := p.y - view.position.y
	var b := view.end.y - p.y
	if l < margin:
		d.x = -_ramp(l, margin)
	elif r < margin:
		d.x = _ramp(r, margin)
	if t < margin:
		d.y = -_ramp(t, margin)
	elif b < margin:
		d.y = _ramp(b, margin)
	return d


static func _ramp(dist: float, margin: float) -> float:
	var k := clampf(1.0 - dist / margin, 0.0, 1.0)
	return 0.35 + 0.65 * k * k     # a gentle start, full speed at the edge


static func ease_velocity(vel: Vector2, target: Vector2, dt: float, smooth: float = SMOOTH) -> Vector2:
	## The scroll speed one frame later: eases towards `target` (frame-rate independent).
	if smooth <= 0.0:
		return target
	return vel.lerp(target, 1.0 - exp(-maxf(dt, 0.0) / smooth))


static func step(dir: Vector2, dt: float, speed: float = MAX_SPEED) -> Vector2:
	## Screen pixels the view moves this frame (the content moves the other way).
	return dir * speed * dt
