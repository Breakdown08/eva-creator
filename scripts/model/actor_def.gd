class_name ActorDef
extends RefCounted

var id: String = ""
var display_name: String = ""
var emotions: Array[String] = []
var color: String = "#7aa2c4"


static func create(
	p_id: String,
	p_display_name: String,
	p_emotions: Array[String] = [],
	p_color: String = "#7aa2c4",
) -> ActorDef:
	var item: ActorDef = ActorDef.new()
	item.id = p_id
	item.display_name = p_display_name
	item.emotions = p_emotions.duplicate()
	item.color = p_color
	return item


func has_emotion(emotion_name: String) -> bool:
	if emotion_name.is_empty():
		return true
	return emotions.has(emotion_name)


func to_dict() -> Dictionary:
	var sorted_emotions: Array[String] = emotions.duplicate()
	return { "id": id, "display_name": display_name, "emotions": sorted_emotions, "color": color }


static func from_dict(data: Dictionary) -> ActorDef:
	var item: ActorDef = ActorDef.new()
	item.id = EvaJsonUtil.get_str(data, "id", "")
	item.display_name = EvaJsonUtil.get_str(data, "display_name", item.id)
	item.emotions = EvaJsonUtil.get_str_array(data, "emotions")
	item.color = EvaJsonUtil.get_str(data, "color", "#7aa2c4")
	return item
