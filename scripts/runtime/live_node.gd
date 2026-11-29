class_name EvaLiveNode
extends Node

var node_id: String = ""
var node_kind: String = ""


class StartNode extends EvaLiveNode:
	var next_node_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_START


class SpeechNode extends EvaLiveNode:
	var actor_id: String = ""
	var emotion: String = ""
	var text_key: String = ""
	var text_ru: String = ""
	var text_en: String = ""
	var notes: String = ""
	var next_node_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_SPEECH


class ChoiceNode extends EvaLiveNode:
	# Array of {id, text_key, text_ru, text_en, condition, next_node_id}
	var options: Array[Dictionary] = []


	func _init() -> void:
		node_kind = NodeDef.TYPE_CHOICE


class BranchNode extends EvaLiveNode:
	# Array of {condition, label, next_node_id}
	var branches: Array[Dictionary] = []
	var else_next_node_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_BRANCH


class SetVarNode extends EvaLiveNode:
	var var_id: String = ""
	var op: String = "="
	var value: String = ""
	var next_node_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_SET_VAR


class CommandNode extends EvaLiveNode:
	var command_id: String = ""
	var payload_json: String = "{}"
	var wait_for_result: bool = true
	var next_node_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_COMMAND


class EndNode extends EvaLiveNode:
	var next_episode_id: String = ""


	func _init() -> void:
		node_kind = NodeDef.TYPE_END
