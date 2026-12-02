class_name EdgePan
extends RefCounted
## Edge scrolling (as in strategy / MOBA games), pure: with the pointer near an edge
## of the farm view the camera scrolls that way, faster the closer it gets. A short
## dwell keeps a pointer that is only crossing the edge (on its way to a panel) from
## scrolling the view.

const MARGIN := 26.0          ## px from the edge where scrolling starts
const MAX_SPEED := 1100.0     ## screen px per second at the very edge
const DWELL := 0.15           ## s the pointer must stay in the edge band before scrolling


static func direction(p: Vector2, view: Rect2, margin: float = MARGIN) -> Vector2:
	## Scroll direction and strength (each axis -1..1) for a pointer at p inside the view
	## rect; zero away from the edges and outside the view. Strength rises quadratically
	## towards the edge.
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
	return 0.25 + 0.75 * k * k     # a gentle start, full speed at the edge


static func step(dir: Vector2, dt: float, speed: float = MAX_SPEED) -> Vector2:
	## Screen pixels the view moves this frame (the content moves the other way).
	return dir * speed * dt
