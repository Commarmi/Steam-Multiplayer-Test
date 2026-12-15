extends Node
class_name Gamec

@export var Map:Mapa


func SpawnPlayer(P:OnlinePlayerBeta):if Map != null:Map.SpawnPlayer(P)
