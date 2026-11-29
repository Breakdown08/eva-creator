class_name StoryProject
extends RefCounted

const SCHEMA_VERSION: int = 1

var schema_version: int = SCHEMA_VERSION
var project_name: String = "Untitled Story"
var actors: Array[ActorDef] = []
var variables: Array[VarDef] = []
var commands: Array[CommandDef] = []
var episodes: Array[EpisodeDef] = []


static func create_starter(p_name: String = "New Story") -> StoryProject:
	var proj: StoryProject = StoryProject.new()
	proj.project_name = p_name
	proj.actors.append(ActorDef.create("narrator", "Рассказчик", [], "#6e8898"))
	proj.actors.append(ActorDef.create("hero", "Герой", ["neutral", "warm"], "#7aa2c4"))

	var ep: EpisodeDef = EpisodeDef.create("episode_01", "Эпизод 1")
	var n_start: NodeDef = NodeDef.create("start", NodeDef.TYPE_START, Vector2(60.0, 180.0))
	var n_speech: NodeDef = NodeDef.create("intro_01", NodeDef.TYPE_SPEECH, Vector2(360.0, 150.0))
	n_speech.actor_id = "narrator"
	n_speech.text_ru = "Начало новой истории."
	n_speech.text_en = "The beginning of a new story."
	var n_end: NodeDef = NodeDef.create("end_01", NodeDef.TYPE_END, Vector2(720.0, 180.0))
	ep.nodes.append(n_start)
	ep.nodes.append(n_speech)
	ep.nodes.append(n_end)
	var _c1: bool = ep.add_connection("start", 0, "intro_01", 0)
	var _c2: bool = ep.add_connection("intro_01", 0, "end_01", 0)
	proj.episodes.append(ep)
	return proj


func get_actor(actor_id: String) -> ActorDef:
	for a: ActorDef in actors:
		if a.id == actor_id:
			return a
	return null


func has_actor(actor_id: String) -> bool:
	return get_actor(actor_id) != null


func get_variable(var_id: String) -> VarDef:
	for v: VarDef in variables:
		if v.id == var_id:
			return v
	return null


func has_variable(var_id: String) -> bool:
	return get_variable(var_id) != null


func get_command(command_id: String) -> CommandDef:
	for c: CommandDef in commands:
		if c.id == command_id:
			return c
	return null


func has_command(command_id: String) -> bool:
	return get_command(command_id) != null


func get_episode(episode_id: String) -> EpisodeDef:
	for ep: EpisodeDef in episodes:
		if ep.id == episode_id:
			return ep
	return null


func has_episode(episode_id: String) -> bool:
	return get_episode(episode_id) != null


func generate_episode_id(prefix: String = "episode") -> String:
	var clean_prefix: String = prefix.strip_edges().to_lower()
	if clean_prefix.is_empty() or not EpisodeDef.is_valid_id(clean_prefix):
		clean_prefix = "episode"
	var idx: int = 1
	while idx < 10000:
		var candidate: String = "%s_%02d" % [clean_prefix, idx]
		if not has_episode(candidate):
			return candidate
		idx += 1
	return "%s_%d" % [clean_prefix, episodes.size() + 1]


func rename_episode(old_id: String, new_id: String) -> bool:
	var clean: String = new_id.strip_edges()
	if not EpisodeDef.is_valid_id(clean) or clean == old_id or has_episode(clean):
		return false
	var ep: EpisodeDef = get_episode(old_id)
	if ep == null:
		return false
	ep.id = clean
	for item_ep: EpisodeDef in episodes:
		for nd: NodeDef in item_ep.nodes:
			if nd.node_type == NodeDef.TYPE_END and nd.next_episode_id == old_id:
				nd.next_episode_id = clean
	return true


func to_dict() -> Dictionary:
	var actors_out: Array[Dictionary] = []
	for a: ActorDef in actors:
		actors_out.append(a.to_dict())

	var vars_out: Array[Dictionary] = []
	for v: VarDef in variables:
		vars_out.append(v.to_dict())

	var cmds_out: Array[Dictionary] = []
	for c: CommandDef in commands:
		cmds_out.append(c.to_dict())

	var eps_out: Array[Dictionary] = []
	for ep: EpisodeDef in episodes:
		eps_out.append(ep.to_dict())

	return {
		"schema_version": schema_version,
		"project_name": project_name,
		"actors": actors_out,
		"variables": vars_out,
		"commands": cmds_out,
		"episodes": eps_out,
	}


func to_json_string() -> String:
	return JSON.stringify(to_dict(), "  ", true) + "\n"


static func from_dict(data: Dictionary) -> StoryProject:
	var proj: StoryProject = StoryProject.new()
	proj.schema_version = EvaJsonUtil.get_int(data, "schema_version", SCHEMA_VERSION)
	proj.project_name = EvaJsonUtil.get_str(data, "project_name", "Untitled Story")

	var raw_actors: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "actors")
	for ad: Dictionary in raw_actors:
		proj.actors.append(ActorDef.from_dict(ad))

	var raw_vars: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "variables")
	for vd: Dictionary in raw_vars:
		proj.variables.append(VarDef.from_dict(vd))

	var raw_cmds: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "commands")
	for cd: Dictionary in raw_cmds:
		proj.commands.append(CommandDef.from_dict(cd))

	var raw_eps: Array[Dictionary] = EvaJsonUtil.get_dict_array(data, "episodes")
	for ed: Dictionary in raw_eps:
		proj.episodes.append(EpisodeDef.from_dict(ed))

	return proj


static func from_json_string(json_text: String) -> StoryProject:
	var parser: JSON = JSON.new()
	var err: Error = parser.parse(json_text)
	if err != OK:
		return null
	if typeof(parser.data) != TYPE_DICTIONARY:
		return null
	var root: Dictionary = parser.data
	return from_dict(root)


func save_to_file(path: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var ok: bool = file.store_string(to_json_string())
	file.close()
	return OK if ok else ERR_FILE_CANT_WRITE


static func load_from_file(path: String) -> StoryProject:
	if not FileAccess.file_exists(path):
		return null
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text: String = file.get_as_text()
	file.close()
	return from_json_string(text)
