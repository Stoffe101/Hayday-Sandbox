extends TestCase
## Edge scrolling (EdgePan): scrolls only near the view's edges, towards them,
## faster closer to the edge; nothing in the middle or outside the view.

const VIEW := Rect2(100, 50, 800, 600)


func test_edges_and_middle() -> void:
	assert_eq(EdgePan.direction(VIEW.get_center(), VIEW), Vector2.ZERO, "the middle: still")
	assert_eq(EdgePan.direction(Vector2(20, 300), VIEW), Vector2.ZERO, "outside the view (over a panel): still")
	var r := EdgePan.direction(Vector2(VIEW.end.x - 1, 300), VIEW)
	assert_true(r.x > 0.9 and r.y == 0.0, "right edge: scrolls right (%s)" % str(r))
	var l := EdgePan.direction(Vector2(VIEW.position.x + 1, 300), VIEW)
	assert_true(l.x < -0.9, "left edge: scrolls left")
	var c := EdgePan.direction(Vector2(VIEW.position.x + 2, VIEW.position.y + 2), VIEW)
	assert_true(c.x < 0.0 and c.y < 0.0, "top-left corner: diagonal")


func test_faster_closer_to_the_edge() -> void:
	var near := EdgePan.direction(Vector2(VIEW.end.x - 2, 300), VIEW).x
	var far := EdgePan.direction(Vector2(VIEW.end.x - EdgePan.MARGIN + 2, 300), VIEW).x
	assert_true(near > far and far > 0.0, "%f > %f > 0" % [near, far])
	assert_eq(EdgePan.direction(Vector2(VIEW.end.x - EdgePan.MARGIN - 1, 300), VIEW), Vector2.ZERO, "just outside the band: still")
	assert_eq(EdgePan.step(Vector2(1, 0), 0.5, 1000.0), Vector2(500, 0))
