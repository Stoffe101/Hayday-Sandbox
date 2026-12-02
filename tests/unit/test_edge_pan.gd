extends TestCase
## Edge scrolling (EdgePan): the window's border band and just past the window scroll at
## full speed; the farm view's inner edges scroll stronger closer to the edge; nothing in
## the middle; the speed eases in and out, the same at any frame rate.

const VIEW := Rect2(100, 50, 800, 600)
const WIN := Vector2(1600, 900)


func test_window_border_and_beyond() -> void:
	assert_eq(EdgePan.window_direction(WIN * 0.5, WIN), Vector2.ZERO, "the middle of the window: still")
	assert_eq(EdgePan.window_direction(Vector2(800, WIN.y - 3), WIN), Vector2(0, 1), "bottom border: down")
	assert_eq(EdgePan.window_direction(Vector2(2, 450), WIN), Vector2(-1, 0), "left border: left")
	assert_eq(EdgePan.window_direction(Vector2(WIN.x - 1, 450), WIN), Vector2(1, 0), "right border: right")
	assert_eq(EdgePan.window_direction(Vector2(800, 0), WIN), Vector2(0, -1), "top border: up")
	assert_eq(EdgePan.window_direction(Vector2(800, WIN.y + 40), WIN), Vector2(0, 1), "just past the bottom (the taskbar): down")
	assert_eq(EdgePan.window_direction(Vector2(-60, 450), WIN), Vector2(-1, 0), "just past the left edge: left")
	assert_eq(EdgePan.window_direction(Vector2(800, WIN.y + EdgePan.OVERSHOOT + 5), WIN), Vector2.ZERO, "far beyond (another screen): still")
	var c := EdgePan.window_direction(Vector2(1, 1), WIN)
	assert_true(c.x < 0.0 and c.y < 0.0 and is_equal_approx(c.length(), 1.0), "a corner: diagonal, no faster (%s)" % str(c))
	assert_eq(EdgePan.window_direction(Vector2(EdgePan.OUTER + 1, 450), WIN), Vector2.ZERO, "just inside the border band: still")


func test_inner_edges_stronger_closer() -> void:
	assert_eq(EdgePan.direction(VIEW.get_center(), VIEW), Vector2.ZERO, "the middle: still")
	assert_eq(EdgePan.direction(Vector2(20, 300), VIEW), Vector2.ZERO, "outside the view (over a panel): still")
	var r := EdgePan.direction(Vector2(VIEW.end.x - 1, 300), VIEW)
	assert_true(r.x > 0.9 and r.y == 0.0, "right edge: scrolls right (%s)" % str(r))
	var near := EdgePan.direction(Vector2(VIEW.end.x - 2, 300), VIEW).x
	var far := EdgePan.direction(Vector2(VIEW.end.x - EdgePan.INNER + 2, 300), VIEW).x
	assert_true(near > far and far > 0.0, "%f > %f > 0" % [near, far])
	assert_eq(EdgePan.direction(Vector2(VIEW.end.x - EdgePan.INNER - 1, 300), VIEW), Vector2.ZERO, "just outside the band: still")


func test_speed_eases_in_and_out() -> void:
	var target := Vector2(1000, 0)
	var v := Vector2.ZERO
	var seen: Array = []
	for i in 6:
		v = EdgePan.ease_velocity(v, target, 1.0 / 60.0)
		seen.append(v.x)
	assert_true(seen[0] > 0.0 and seen[0] < 300.0, "starts gently (%.0f px/s after one frame)" % seen[0])
	for i in range(1, seen.size()):
		assert_true(seen[i] > seen[i - 1], "and speeds up smoothly")
	for i in 120:
		v = EdgePan.ease_velocity(v, target, 1.0 / 60.0)
	assert_true(absf(v.x - 1000.0) < 1.0, "reaches full speed (%.1f)" % v.x)
	var a := EdgePan.ease_velocity(EdgePan.ease_velocity(Vector2.ZERO, target, 0.01), target, 0.01)
	var b := EdgePan.ease_velocity(Vector2.ZERO, target, 0.02)
	assert_true(a.distance_to(b) < 0.01, "frame-rate independent (%s vs %s)" % [str(a), str(b)])
	var stop := EdgePan.ease_velocity(Vector2(1000, 0), Vector2.ZERO, 1.0 / 60.0)
	assert_true(stop.x > 0.0 and stop.x < 1000.0, "and slows down instead of stopping dead")
