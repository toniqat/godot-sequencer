extends RefCounted
## Base for unit test files: methods named test_* are run by run_tests.gd. Assertions record
## failures instead of stopping, so one run reports every broken check.

var tree: SceneTree
var failures: Array[String] = []
var checks := 0
## Errors the test makes on purpose (push_error, engine errors): [{part, count}]. See expect_error.
var expected_errors: Array[Dictionary] = []


func ok(cond: bool, msg := "") -> void:
	checks += 1
	if not cond:
		failures.append("expected true: " + msg)


func eq(a: Variant, b: Variant, msg := "") -> void:
	checks += 1
	if typeof(a) != typeof(b) or a != b:
		failures.append("%s: got %s, expected %s" % [msg, str(a), str(b)])


func near(a: float, b: float, eps := 1e-5, msg := "") -> void:
	checks += 1
	if is_nan(a) or is_nan(b) or absf(a - b) > eps:
		failures.append("%s: got %.7f, expected %.7f (eps %f)" % [msg, a, b, eps])


func near_v3(a: Vector3, b: Vector3, eps := 1e-4, msg := "") -> void:
	checks += 1
	if a.distance_to(b) > eps:
		failures.append("%s: got %s, expected %s" % [msg, str(a), str(b)])


func near_xf(a: Transform3D, b: Transform3D, eps := 1e-4, msg := "") -> void:
	checks += 1
	var d := a.origin.distance_to(b.origin)
	var db := 0.0
	for i in 3:
		db = maxf(db, (a.basis[i] - b.basis[i]).length())
	if d > eps or db > eps:
		failures.append("%s: transform differs (pos %.6f, basis %.6f)\n    got %s\n    exp %s" % [msg, d, db, a, b])


## Declares that the test logs an error containing `part`, exactly `count` times. The runner
## fails the test on any other error (and on every script error), and when this one is missing.
func expect_error(part: String, count := 1) -> void:
	expected_errors.append({part = part, count = count})


## A player under the tree root, cleaned up by the runner after the test.
func make_player(seq: CineSequence) -> CinePlayer:
	var p := CinePlayer.new()
	p.sequence = seq
	tree.root.add_child(p)
	p.lookup_root = tree.root
	return p


func add_node(n: Node, node_name: String) -> Node:
	n.name = node_name
	tree.root.add_child(n)
	return n


func before_each() -> void:
	pass


func after_each() -> void:
	for c in tree.root.get_children():
		c.queue_free()
	CineRegistry.reset()
