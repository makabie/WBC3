class_name Walrus
extends RigidBody2D
## Ein Walross – modusneutral (für Eisscholle, Arena, Rennen …).
##
## Auf dem HOST ist das ein echter Physik-Körper: Er liest die Eingabe des
## Spielers (InputSync), rutscht, rammt, sprintet usw.
## Auf den CLIENTS ist er eingefroren und zeigt nur die Position an, die der
## Host schickt (sanft nachgezogen, damit es flüssig aussieht).
##
## Alle Zahlen mit @export kann man im Inspektor von walrus.tscn anpassen.

const BASE_MASS := 10.0

# Bits für den Zustand, der übers Netz geht (siehe get_flags()).
const FLAG_ALIVE := 1
const FLAG_SPRINT := 2
const FLAG_ANCHOR := 4
const FLAG_ROAR := 8
const FLAG_SLIP := 16
const FLAG_SPRINT_READY := 32
const FLAG_TUSK_READY := 64
const FLAG_ANCHOR_READY := 128
const FLAG_CRY_READY := 256
const FLAG_TUSK := 512
## Power-ups (z. B. Fische auf der Eisscholle) – siehe apply_powerup()
const FLAG_BLUBBER := 1024
const FLAG_SPIKES := 2048
const FLAG_MEGAPHONE := 4096
## Gebremst (Modus-Effekt, z. B. Schrei-Bremse im Rennen). 1024–4096 sind für
## Power-ups belegt.
const FLAG_BRAKED := 8192

## Power-up-Typen, die das Walross kennt (der Modus legt sie aus)
const POWERUPS: PackedStringArray = ["hering", "blubber", "spikes", "megafon"]

@export_group("Rutschen")
## Beschleunigung in Pixel/s² – klein = träge Walrosse
@export var acceleration := 520.0
## Ab dieser Geschwindigkeit wird gebremst (außer beim Sprint)
@export var max_speed := 300.0
## Bremswirkung des Eises (klein = rutschig). Faustregel: Ein Stoß mit
## Geschwindigkeit v rutscht etwa v ÷ ice_damp Pixel weit.
@export var ice_damp := 1.5
## Wie schnell sich das Walross in die Laufrichtung dreht
@export var turn_speed := 8.0

@export_group("Bauchklatscher-Sprint")
@export var sprint_speed := 520.0
@export var sprint_duration := 0.45
@export var sprint_cooldown := 3.0
## Wer sprintet, ist so viel schwerer (schwer zu schubsen)
@export var sprint_mass_factor := 2.5
## Stoß, den ein Sprint-Treffer dem anderen gibt
@export var sprint_hit_push := 600.0

@export_group("Stoßzahn-Hieb")
@export var tusk_push := 320.0
@export var tusk_range := 72.0
@export var tusk_cooldown := 1.0
@export var tusk_lunge := 100.0

@export_group("Ankern")
@export var anchor_duration := 0.6
@export var anchor_cooldown := 2.0
@export var anchor_damp := 10.0
@export var anchor_mass_factor := 4.0

@export_group("Battle Cry")
@export var cry_cooldown := 8.0
## So lange steht man nach dem Brüllen still
@export var roar_freeze := 0.5

@export_group("Power-ups")
## Blubber-Schicht: so viel schwerer (Stöße wirken entsprechend schwächer)
@export var blubber_mass_factor := 2.0
## Spikes: so schnell (px/s²) erreicht das Walross die gewünschte
## Geschwindigkeit – direkte Steuerung statt Rutschen
@export var spikes_accel := 1500.0

## Netzwerk-ID des Spielers, dem das Walross gehört.
var peer_id := 0
## Nummer in der Herde (für kompakte Netzwerkpakete).
var slot := 0
var color := Color.WHITE
var display_name := ""
## Blickrichtung in Radiant (0 = nach rechts).
var facing := 0.0
var alive := true
## Darf der Spieler steuern? (z. B. aus während des Countdowns)
var controls_enabled := false
## Modus kann das Eis rutschiger machen (< 1) oder stumpfer (> 1).
var friction_factor := 1.0
## Geschwindigkeit des Eises unter dem Walross (px/s, z. B. treibende
## Schollen). Setzt der Modus auf dem Host; Standard: ruhendes Eis.
## Die Reibung wirkt relativ zum Eis – so wird das Walross mitgenommen.
var ice_velocity := Vector2.ZERO
## Wind (Zieltempo in px/s, z. B. ein Schneesturm). Setzt der Modus auf dem
## Host. Die Kraft hängt an der normalen Eis-Reibung: Ankern hält dagegen,
## glatteres Eis (Sudden Death) macht den Wind nicht stärker.
var wind := Vector2.ZERO
## Masse relativ zur Standardmasse (z. B. ein schwerer Eisbär). Setzt der
## Modus auf dem Host; Standard: wie bisher.
var mass_factor := 1.0
## Eigene Zeichnung, func(ci: CanvasItem, w: Walrus) -> void. Ungesetzt
## zeichnet WalrusPainter das Walross wie bisher. Setzt der Modus auf allen PCs.
var painter: Callable
## Blick folgt dem Zielpunkt der Maus (input "aim") statt der Laufrichtung –
## auch im Stehen und beim Brüllen, nur nicht beim Ausrutschen. Der Sprint
## geht dann in Laufrichtung (ohne Eingabe in Blickrichtung). Setzt der
## Modus auf dem Host (z. B. die Arena); Standard: wie bisher.
var face_aim := false

## Wer hat uns zuletzt berührt? (Für Punkte „Rausschubser“.)
var last_touched_by := 0
var last_touched_time := -100.0
var last_cry_time := -100.0

# Restzeiten der Zustände (Sekunden)
var sprint_time := 0.0
var anchor_time := 0.0
var roar_time := 0.0
var slip_time := 0.0
var tusk_time := 0.0
# Abklingzeiten (Sekunden)
var sprint_cd := 0.0
var tusk_cd := 0.0
var anchor_cd := 0.0
var cry_cd := 0.0
# Power-ups: Restzeiten (Sekunden) und Megafon (bis zum nächsten Schrei)
var blubber_time := 0.0
var spikes_time := 0.0
var megaphone := false
## Aus: Brüllen kostet kein Tempo und keine Steuerung (Maul und Abklingzeit
## bleiben). Der Modus setzt das nach dem Aufstellen.
var roar_slows := true
## Gebremst (brake): Restzeit und Faktor für Beschleunigung und Höchsttempo.
var slow_time := 0.0
var slow_factor := 1.0

## Nur auf Clients: zuletzt empfangener Zustand.
var flags := FLAG_ALIVE
## Geschwindigkeit – auf dem Host echt, auf Clients aus der Bewegung geschätzt.
var velocity_estimate := Vector2.ZERO

var _is_authority := true
## Kollisionsebenen vom Start – revive() stellt sie wieder her
var _start_layer := 1
var _start_mask := 1
var _prev_flags := FLAG_ALIVE
var _target_position := Vector2.ZERO
var _target_facing := 0.0
## Die Herde liefert Nachbarn für den Stoßzahn-Hieb.
var herd: Node = null

@onready var _visual: Node2D = $Visual
@onready var _name_label: Label = $NameLabel


func _ready() -> void:
	mass = BASE_MASS
	gravity_scale = 0.0
	lock_rotation = true
	linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	contact_monitor = true
	max_contacts_reported = 6
	body_entered.connect(_on_body_entered)
	_name_label.text = display_name
	_name_label.add_theme_color_override("font_color", color)
	_target_position = position
	_start_layer = collision_layer
	_start_mask = collision_mask
	if not _is_authority:
		# Clients: Körper ganz aus der Physik-Welt nehmen. Sonst schreibt die
		# Physik-Engine die alte Position immer wieder zurück und das Walross
		# „klebt“ am Startpunkt, obwohl der Host neue Positionen schickt.
		PhysicsServer2D.body_set_space(get_rid(), RID())


## Wird von der Herde direkt nach dem Erzeugen aufgerufen.
func setup(new_peer_id: int, new_slot: int, start_facing: float, is_authority: bool) -> void:
	peer_id = new_peer_id
	slot = new_slot
	facing = start_facing
	_target_facing = start_facing
	color = Network.player_color(peer_id)
	display_name = Network.player_name(peer_id)
	_is_authority = is_authority
	if not is_authority:
		# Clients rechnen keine Physik: einfrieren und Kollision aus.
		freeze = true
		freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
		collision_layer = 0
		collision_mask = 0


# ---------------------------------------------------------------------------
# Host: Physik und Steuerung
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _is_authority or not alive:
		return
	_tick_timers(delta)
	var input: Dictionary = InputSync.get_input(peer_id) if controls_enabled else InputSync.EMPTY_INPUT
	var can_act := controls_enabled and anchor_time <= 0.0 and (roar_time <= 0.0 or not roar_slows) and slip_time <= 0.0

	# Rutschen (die Kraft kommt unten, nach den Körperwerten)
	var dir: Vector2 = input["dir"] if can_act else Vector2.ZERO
	if face_aim:
		_turn_to_aim(input, delta)
	elif dir.length() > 0.1:
		facing = lerp_angle(facing, dir.angle(), clampf(turn_speed * delta, 0.0, 1.0))

	# Aktionen
	if can_act and input["sprint"] and sprint_cd <= 0.0:
		_start_sprint(dir)
	if can_act and input["tusk"] and tusk_cd <= 0.0:
		_tusk_strike()
	if controls_enabled and input["anchor"] and anchor_cd <= 0.0 and slip_time <= 0.0:
		_start_anchor()

	_update_body_properties()
	if _spikes_grip():
		# Spikes: direkte Steuerung per Impuls (linear_velocity direkt zu
		# setzen könnte Stöße desselben Ticks überschreiben). Kein Rutschen,
		# kein Wind, glatteres Eis wirkt nicht – nur das Eis trägt mit.
		var target := dir.limit_length() * max_speed + ice_velocity
		var v := linear_velocity.move_toward(target, spikes_accel * delta)
		apply_central_impulse((v - linear_velocity) * mass)
		return
	var braked := slow_time > 0.0
	var accel := acceleration * (slow_factor if braked else 1.0)
	var top_speed := max_speed * (slow_factor if braked else 1.0)
	if can_act and dir.length() > 0.1:
		apply_central_force(dir.normalized() * accel * mass)
	# Reibung relativ zum Eis: Die Dämpfung bremst zur Eis-Geschwindigkeit hin
	apply_central_force(ice_velocity * linear_damp * mass)
	apply_central_force(wind * ice_damp * friction_factor * mass)

	# Höchstgeschwindigkeit sanft begrenzen (Sprint und Stöße dürfen schneller sein)
	var speed := linear_velocity.length()
	if speed > top_speed and sprint_time <= 0.0 and can_act:
		linear_velocity = linear_velocity.normalized() * lerpf(speed, top_speed, 3.0 * delta)


func _tick_timers(delta: float) -> void:
	sprint_time = maxf(sprint_time - delta, 0.0)
	anchor_time = maxf(anchor_time - delta, 0.0)
	roar_time = maxf(roar_time - delta, 0.0)
	slow_time = maxf(slow_time - delta, 0.0)
	slip_time = maxf(slip_time - delta, 0.0)
	tusk_time = maxf(tusk_time - delta, 0.0)
	sprint_cd = maxf(sprint_cd - delta, 0.0)
	tusk_cd = maxf(tusk_cd - delta, 0.0)
	anchor_cd = maxf(anchor_cd - delta, 0.0)
	cry_cd = maxf(cry_cd - delta, 0.0)
	blubber_time = maxf(blubber_time - delta, 0.0)
	spikes_time = maxf(spikes_time - delta, 0.0)


## Masse und Bremswirkung je nach Zustand.
func _update_body_properties() -> void:
	var m := BASE_MASS * mass_factor
	var damp := ice_damp * friction_factor
	if sprint_time > 0.0:
		m *= sprint_mass_factor
	if anchor_time > 0.0:
		m *= anchor_mass_factor
		damp = anchor_damp
	if slip_time > 0.0:
		damp = 0.05 # auf dem Fisch: fast keine Reibung
	if blubber_time > 0.0:
		m *= blubber_mass_factor
	if _spikes_grip():
		damp = 0.0 # Spikes steuern die Geschwindigkeit selbst
	mass = m
	linear_damp = damp


## Greifen die Spikes gerade? (nicht beim Sprint, Brüllen, Ankern, Rutschen)
func _spikes_grip() -> bool:
	return spikes_time > 0.0 and controls_enabled and sprint_time <= 0.0 		and roar_time <= 0.0 and anchor_time <= 0.0 and slip_time <= 0.0


func facing_vector() -> Vector2:
	return Vector2.from_angle(facing)


## face_aim: zum Zielpunkt drehen (schneller als beim Laufen, damit Zielen
## sich direkt anfühlt). Beim Ausrutschen und ohne Steuerung nicht.
func _turn_to_aim(input: Dictionary, delta: float) -> void:
	if not controls_enabled or slip_time > 0.0:
		return
	var to_aim: Vector2 = input.get("aim", position) - position
	if to_aim.length() > 1.0:
		facing = lerp_angle(facing, to_aim.angle(), clampf(turn_speed * 2.5 * delta, 0.0, 1.0))


## dir = Laufrichtung. Mit face_aim geht der Sprint in Laufrichtung (ohne
## Eingabe in Blickrichtung), sonst wie immer in Blickrichtung.
func _start_sprint(dir: Vector2 = Vector2.ZERO) -> void:
	sprint_time = sprint_duration
	sprint_cd = sprint_cooldown
	var sprint_dir := dir.normalized() if face_aim and dir.length() > 0.1 else facing_vector()
	var dv := sprint_dir * sprint_speed - linear_velocity * 0.3
	apply_central_impulse(dv * mass)


func _tusk_strike() -> void:
	tusk_time = 0.2
	tusk_cd = tusk_cooldown
	apply_central_impulse(facing_vector() * tusk_lunge * mass)
	if herd == null:
		return
	for other: Walrus in herd.get_alive_walruses():
		if other == self:
			continue
		var to_other := other.position - position
		# Nur wer vorne in Reichweite steht, wird getroffen.
		if to_other.length() <= tusk_range + 26.0 and facing_vector().dot(to_other.normalized()) > 0.4:
			other.receive_push(to_other.normalized() * tusk_push, peer_id)


func _start_anchor() -> void:
	anchor_time = anchor_duration
	anchor_cd = anchor_cooldown
	linear_velocity *= 0.3


func _on_body_entered(body: Node) -> void:
	if not _is_authority or not alive:
		return
	var other := body as Walrus
	if other == null or not other.alive:
		return
	other.mark_touch(peer_id)
	mark_touch(other.peer_id)
	if sprint_time > 0.0:
		# Bauchklatscher-Treffer! Der andere fliegt weg.
		var dir := (other.position - position).normalized()
		other.receive_push(dir * sprint_hit_push, peer_id)


## Von außen gestoßen werden (Hieb, Sprint, Battle Cry, Modus-Effekte).
## dv = gewünschte Geschwindigkeitsänderung bei normaler Masse.
## Wer gerade schwerer ist (Sprint, Anker), fliegt entsprechend weniger weit.
func receive_push(dv: Vector2, from_peer_id: int) -> void:
	if not alive:
		return
	apply_central_impulse(dv * BASE_MASS)
	mark_touch(from_peer_id)


func mark_touch(from_peer_id: int) -> void:
	if from_peer_id != peer_id and from_peer_id != 0:
		last_touched_by = from_peer_id
		last_touched_time = Time.get_ticks_msec() / 1000.0


## Wer hat uns in den letzten `window` Sekunden zuletzt berührt? 0 = niemand.
func get_recent_pusher(window: float = 6.0) -> int:
	var now := Time.get_ticks_msec() / 1000.0
	return last_touched_by if now - last_touched_time <= window else 0


## Battle Cry wurde ausgelöst: kurz stillstehen, Abklingzeit starten.
func start_roar() -> void:
	roar_time = roar_freeze
	cry_cd = cry_cooldown
	last_cry_time = Time.get_ticks_msec() / 1000.0
	if roar_slows:
		linear_velocity *= 0.2


func can_battle_cry() -> bool:
	return alive and controls_enabled and cry_cd <= 0.0


## Host: ausbremsen. Das Tempo sinkt einmal um `factor`; solange `duration`
## läuft, gelten Beschleunigung und Höchsttempo mal `factor`. Sprint bleibt
## erlaubt. Läuft schon eine Bremsung, gilt die stärkere (kleinerer Faktor)
## und die längere Restzeit.
func brake(duration: float, factor: float) -> void:
	if not alive or duration <= 0.0:
		return
	if slow_time > 0.0:
		slow_factor = minf(slow_factor, factor)
		slow_time = maxf(slow_time, duration)
	else:
		slow_factor = factor
		slow_time = duration
	linear_velocity *= factor


## Ausrutschen (z. B. auf einem Fisch): kurz keine Kontrolle, kreiselt.
func slip(duration: float, from_peer_id: int = 0) -> void:
	if not alive or slip_time > 0.0 or spikes_time > 0.0:
		return # mit Spikes rutscht man nicht aus
	slip_time = duration
	apply_central_impulse(Vector2.from_angle(randf() * TAU) * 120.0 * mass)
	mark_touch(from_peer_id)


# ---------------------------------------------------------------------------
# Power-ups (Host) – modusneutral, der Modus entscheidet, wann es sie gibt
# ---------------------------------------------------------------------------

## Power-up einsammeln. type aus POWERUPS, duration = Wirkdauer (Sekunden)
## für Blubber-Schicht und Spikes. Erneutes Einsammeln setzt die Dauer neu,
## verschiedene Power-ups wirken gleichzeitig.
func apply_powerup(type: String, duration: float) -> void:
	if not alive:
		return
	match type:
		"hering":
			cry_cd = 0.0 # Battle Cry sofort wieder bereit
		"blubber":
			blubber_time = duration
		"spikes":
			spikes_time = duration
		"megafon":
			megaphone = true


## Battle Cry: Megafon verbrauchen. true = dieser Schrei wird ein Urschrei.
func consume_megaphone() -> bool:
	var had := megaphone
	megaphone = false
	return had


## Alle Power-ups weg (Rundenende).
func clear_powerups() -> void:
	blubber_time = 0.0
	spikes_time = 0.0
	megaphone = false


## Host: sofort an einen Ort setzen, Tempo null (z. B. Startaufstellung oder
## Zielscholle im Rennen). Der Physik-Zustand wird direkt gesetzt, sonst
## überschreibt die Physik-Engine die neue Position wieder.
func place_at(pos: Vector2, new_facing: float) -> void:
	position = pos
	facing = new_facing
	_target_position = pos
	_target_facing = new_facing
	linear_velocity = Vector2.ZERO
	var body := get_rid()
	PhysicsServer2D.body_set_state(body, PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, pos))
	PhysicsServer2D.body_set_state(body, PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


## Host: Das Walross ist ins Wasser gefallen.
func fall_into_water() -> void:
	knock_out()


## Host: Gegenstück zu fall_into_water(): zurück ins Spiel an einem Ort (z. B.
## auf die Rennstrecke). Alle Zustände und Zeiten sind weg, die Steuerung
## schaltet der Modus selbst wieder an.
func revive(pos: Vector2, new_facing: float) -> void:
	if alive:
		return
	freeze = false
	collision_layer = _start_layer
	collision_mask = _start_mask
	place_at(pos, new_facing)
	sprint_time = 0.0
	anchor_time = 0.0
	roar_time = 0.0
	slip_time = 0.0
	tusk_time = 0.0
	slow_time = 0.0
	slow_factor = 1.0
	last_touched_by = 0
	alive = true
	_on_alive_changed()


## Host: Das Walross scheidet aus (ins Wasser gefallen, abgeschossen …).
func knock_out() -> void:
	if not alive:
		return
	alive = false
	controls_enabled = false
	set_deferred("freeze", true)
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_on_alive_changed()


# ---------------------------------------------------------------------------
# Netzwerk-Zustand
# ---------------------------------------------------------------------------

## Zustand als Bits (für das Netzwerkpaket).
func get_flags() -> int:
	var f := 0
	if alive: f |= FLAG_ALIVE
	if sprint_time > 0.0: f |= FLAG_SPRINT
	if anchor_time > 0.0: f |= FLAG_ANCHOR
	if roar_time > 0.0: f |= FLAG_ROAR
	if slip_time > 0.0: f |= FLAG_SLIP
	if tusk_time > 0.0: f |= FLAG_TUSK
	if sprint_cd <= 0.0: f |= FLAG_SPRINT_READY
	if tusk_cd <= 0.0: f |= FLAG_TUSK_READY
	if anchor_cd <= 0.0: f |= FLAG_ANCHOR_READY
	if cry_cd <= 0.0: f |= FLAG_CRY_READY
	if blubber_time > 0.0: f |= FLAG_BLUBBER
	if spikes_time > 0.0: f |= FLAG_SPIKES
	if megaphone: f |= FLAG_MEGAPHONE
	if slow_time > 0.0: f |= FLAG_BRAKED
	return f


## Client: neuer Zustand vom Host.
func apply_snapshot(pos: Vector2, new_facing: float, new_flags: int) -> void:
	_target_position = pos
	_target_facing = new_facing
	var was_alive := alive
	flags = new_flags
	alive = flags & FLAG_ALIVE != 0
	if was_alive != alive:
		if alive:
			position = pos # wiedergekommen: direkt hin, nicht dorthin gleiten
		_on_alive_changed()


func _process(delta: float) -> void:
	if _is_authority:
		flags = get_flags()
		velocity_estimate = linear_velocity
	else:
		# Sanft zur Host-Position gleiten (bei großen Sprüngen direkt setzen).
		var old_position := position
		if position.distance_to(_target_position) > 200.0:
			position = _target_position
		else:
			position = position.lerp(_target_position, 1.0 - exp(-25.0 * delta))
		if delta > 0.0:
			velocity_estimate = velocity_estimate.lerp((position - old_position) / delta, 0.3)
		facing = lerp_angle(facing, _target_facing, 1.0 - exp(-25.0 * delta))
	_play_state_sounds()
	_visual.queue_redraw()


## Sounds, wenn ein Zustand neu beginnt (läuft auf allen PCs gleich).
func _play_state_sounds() -> void:
	var started := flags & ~_prev_flags
	_prev_flags = flags
	if started & FLAG_SPRINT:
		Sfx.play("sprint", -4.0)
	if started & FLAG_TUSK:
		Sfx.play("hieb", -2.0)
	if started & FLAG_ANCHOR:
		Sfx.play("anker", -6.0)
	if started & FLAG_SLIP:
		Sfx.play("rutschen")
	if started & FLAG_BRAKED:
		Sfx.play("bremse", -4.0)


func _on_alive_changed() -> void:
	_name_label.visible = alive
	if not alive:
		# Ohne Wasser (z. B. Arena) kein Platscher – der eigene Schrei bleibt
		var splash: bool = herd == null or herd.splash_on_death
		if splash:
			Sfx.play("platsch")
		Extras.play_voice(peer_id, "platsch_schrei")
		if herd and splash:
			herd.spawn_splash(position)
