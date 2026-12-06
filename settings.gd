extends RefCounted
# Configurações do jogo, salvas no aparelho.

const PATH := "user://config.cfg"
const COLOR_NAMES: Array[String] = ["VERDE", "AZUL", "VERMELHO", "LARANJA", "ROXO", "ROSA"]
# cor do pelo de cada macaco (rosto, peito, orelhas e pontas das mãos ficam cinza em todos)
const COLORS: Array[Color] = [
	Color(0.38, 0.63, 0.22), Color(0.22, 0.46, 0.82), Color(0.78, 0.20, 0.18),
	Color(0.93, 0.55, 0.12), Color(0.52, 0.28, 0.72), Color(0.92, 0.46, 0.66),
]
const HATS: Array[int] = [2, 0, 1, 3, 1, 2]   # chapéu de cada cor para os bots (o verde usa gorro)
const FUR: Array[float] = [0.3, 0.7, 1.0, 1.4]

static var data := {
	"nick": "VERDINHO", "color": 0, "bots": 2 if OS.has_feature("web") else 4, "ip": "",
	"sens_gyro": 1.0, "sens_touch": 1.0, "sens_pad": 1.0, "gyro": true, "invert_y": false,
	"realism": 0 if OS.has_feature("web") else 1, "vr": true,
	"vr_size": 0.75, "vr_gap": 0.01, "vr_lens": 0.45,
	"third": false, "grab_btn": true, "gore": true, "control": 0, "deadzone": 0.2, "swap_sticks": false,
	"best_time": 0.0, "best_wave": 0, "tutorial": false,
	"hat": 2, "glasses": 0, "shirt": 0, "shirt_color": 0, "neck": 0, "mic": false,
	"mode": 0,   # 0 pega-pega · 1 esconde-esconde · 2 rei da colina
}
static var _loaded := false


static func put(key: String, value: Variant) -> void:
	data[key] = value


# como o seu macaco aparece para os outros
static func me() -> Dictionary:
	return {"nick": data.nick, "color": data.color,
		"outfit": [data.hat, data.glasses, data.shirt, data.shirt_color, data.neck]}


static func load_file() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for k in data.keys():
		data[k] = cf.get_value("jogo", k, data[k])


static func save_file() -> void:
	var cf := ConfigFile.new()
	for k in data.keys():
		cf.set_value("jogo", k, data[k])
	cf.save(PATH)
