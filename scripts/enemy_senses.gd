class_name EnemySenses
extends RefCounted
## What the enemy knows this frame. The state machine decides from this and nothing else,
## so the same snapshot can be turned into the model's prompt later.

var distance := 0.0            ## Pixels to the player.
var sees_player := false       ## No wall between enemy and player.
var player_aims_at_me := false ## The player's aim is within a few degrees of the enemy.
var health_ratio := 1.0        ## 0.0 to 1.0.
var player_health_ratio := 1.0 ## 0.0 to 1.0.
var just_hit_player := false   ## True only on the frame a strike landed.
var cover_nearby := false      ## A spot the player cannot see is within reach.
var left_open := false         ## There is room to circle the player on the enemy's left.
var right_open := false        ## The same on its right.
var since_hit := INF              ## Seconds since a strike last landed.
