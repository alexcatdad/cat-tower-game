extends RefCounted
## Finds the module (sim/actors/<module>.gd) that runs an actor. Modules load on first use,
## so adding an actor kind needs no change here: a definition in definitions/actors.gd names
## its module, and the module file is the behaviour.

const ActorData = preload("res://definitions/actors.gd")
const Actor = preload("res://sim/actors/actor.gd")

static var _modules: Dictionary[String, Actor] = {}
static var _by_body: Dictionary[String, String] = {}


## The module instance for a module name.
static func module(name: String) -> Actor:
	var instance: Actor = _modules.get(name)
	if instance == null:
		var script: GDScript = load("res://sim/actors/%s.gd" % name)
		instance = script.new()
		_modules[name] = instance
	return instance


## The module of the actor whose body has this enemy kind.
static func body_module(kind: String) -> Actor:
	var name: String = _by_body.get(kind, "")
	if not _by_body.has(kind):
		for actor_id: String in ActorData.ACTORS:
			var definition: Dictionary = ActorData.ACTORS[actor_id]
			if definition.get("body") == kind:
				name = definition.module
		_by_body[kind] = name
	return module(name)


## The definition of the actor whose body has this enemy kind.
static func body_actor(kind: String) -> Dictionary:
	for actor_id: String in ActorData.ACTORS:
		var definition: Dictionary = ActorData.ACTORS[actor_id]
		if definition.get("body") == kind:
			return definition
	return {}
