extends Node2D
## Soft contact shadow and inlaid markings beneath the inspection model.
var stage

func _ready():
	process_priority = 1 # Run after the 3D camera has interpolated.
	position = Vector2(915,762)

func _process(_dt):
	if not stage or not stage.library:
		position.x = 915.
		return
	position.x = stage.camera.unproject_position(stage.pivot.global_position).x

func _draw():
	draw_set_transform(Vector2.ZERO,0,Vector2(1,0.19))
	for i in 25:
		draw_circle(Vector2.ZERO,240-i*8,Color(0,0,0,.058))
	for radius in [198,225]:
		draw_arc(Vector2.ZERO,radius,0,TAU,160,Color(.68,.77,.84,.32),2,true)
	for i in 60:
		var v := Vector2.RIGHT.rotated(i * TAU/60)
		draw_line(v*211,v*(224 if i%5 else 194),Color(.88,.88,.84,.51),2,true)
	for i in [0,1,2,3]:
		draw_arc(Vector2.ZERO,227,i*PI/2-.15,i*PI/2+.15,32,Color(.43,.95,.86,.82),6,true)
