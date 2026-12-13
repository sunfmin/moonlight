///|
/// A control's frame in the scene, in scene points as the provider gave them.
#derive(Eq, Debug)
pub(all) struct Rect {
  x : Double
  y : Double
  width : Double
  height : Double
}

///|
/// Whether the frame holds the point: its left and top edges do, its right
/// and bottom edges do not. Points are compared as given, never rounded.
pub fn Rect::holds(self : Rect, x : Double, y : Double) -> Bool {
  x >= self.x &&
  x < self.x + self.width &&
  y >= self.y &&
  y < self.y + self.height
}

///|
/// One control of an inspection: its element, semantic ID, label, frame,
/// traits and value. A field the provider left out reads as empty.
#derive(Eq, Debug)
pub(all) struct Control {
  element : String
  semantic : String
  label : String
  rect : Rect?
  traits : Array[String]
  value : Json
}

///|
/// Whether the control carries `trait`, such as `scrollable` or `secure`.
pub fn Control::has(self : Control, trait_ : String) -> Bool {
  self.traits.contains(trait_)
}

///|
/// Whether the control's frame holds the point; a control without a frame
/// holds none.
pub fn Control::holds(self : Control, x : Double, y : Double) -> Bool {
  self.rect is Some(r) && r.holds(x, y)
}

///|
/// The controls of an inspection, in its order; whatever is not a control
/// is left out.
pub fn controls_of(inspection : Json) -> Array[Control] {
  array(field(inspection, "controls")).filter_map(c => {
    guard c is Object(_) else { None }
    Some({
      element: words(field(c, "element")),
      semantic: words(field(c, "semanticId")),
      label: words(field(c, "label")),
      rect: rect_of(field(c, "rect")),
      traits: array(field(c, "traits")).filter_map(t => {
        guard t is String(t) else { None }
        Some(t)
      }),
      value: field(c, "value"),
    })
  })
}

///|
fn rect_of(json : Json) -> Rect? {
  guard field(json, "x") is Number(x, ..) &&
    field(json, "y") is Number(y, ..) &&
    field(json, "width") is Number(width, ..) &&
    field(json, "height") is Number(height, ..) else {
    return None
  }
  Some({ x, y, width, height, })
}

///|
/// The scroll container under a point of the scene: the topmost scrollable
/// control whose frame holds it. The browser routes a wheel to the app by
/// it, and the live session scrolls by it, so both judge alike.
pub fn scroll_container(
  controls : Array[Control],
  x : Double,
  y : Double,
) -> Control? {
  controls.filter(c => c.has("scrollable") && c.holds(x, y)).last()
}

///|
/// A SceneState: the scenario and variant shown, the variant's size in scene
/// points, the generation of its code, the number of its frame, and the
/// observation of its runtime, `null` when it carries none.
#derive(Eq, Debug)
pub(all) struct State {
  scenario : String
  variant : Json
  width : Double
  height : Double
  generation : Int32
  frame : Int32
  observation : Json
}

///|
/// The state of no scene: nothing shown yet.
pub let no_state : State = {
  scenario: "",
  variant: Json::null(),
  width: 0,
  height: 0,
  generation: 0,
  frame: 0,
  observation: Json::null(),
}

///|
/// The SceneState a provider answered, `no_state`'s fields where it gave none.
pub fn state_of(state : Json) -> State {
  let variant = field(state, "variant")
  {
    scenario: words(field(state, "scenario")),
    variant,
    width: number(field(variant, "width")),
    height: number(field(variant, "height")),
    generation: number(field(state, "generation")).to_int(),
    frame: number(field(state, "frame")).to_int(),
    observation: field(state, "observation"),
  }
}

///|
/// One variant of one scenario the provider shows.
#derive(Eq, Debug)
pub(all) struct Variant {
  scenario : String
  title : String
  variant : Json
}

///|
/// Every variant of every scenario, scenario by scenario.
pub fn variants_of(scenarios : Json) -> Array[Variant] {
  let variants = []
  for s in array(field(scenarios, "scenarios")) {
    for variant in array(field(s, "variants")) {
      variants.push({
        scenario: words(field(s, "id")),
        title: words(field(s, "title")),
        variant,
      })
    }
  }
  variants
}

///|
/// A target a session can be opened for, as `/live/targets` lists it: its
/// key and label, and the runtime that serves it or why none does.
#derive(Eq, Debug)
pub(all) struct Target {
  key : String
  label : String
  available : Bool
  runtime : Json
  remedy : String
}

///|
/// The targets of `/live/targets`, in its order.
pub fn targets_of(answer : Json) -> Array[Target] {
  array(field(answer, "targets")).map(t => {
    key: words(field(t, "key")),
    label: words(field(t, "label")),
    available: field(t, "available") is True,
    runtime: field(t, "runtime"),
    remedy: words(field(t, "remedy")),
  })
}

///|
/// What a route of a live session answered the browser, each field empty
/// when it gave none: the session opened (id, token), its SceneState, why
/// its state was lost, the target it is bound to and the runtime it renders
/// on; or the error, and whether the session has ended.
#derive(Eq, Debug)
pub(all) struct Answer {
  id : String
  token : String
  state : State?
  lost : String
  target : Json
  runtime : Json
  error : String
  ended : Bool
}

///|
/// The answer in `body`, an empty one when it is no JSON.
pub fn answer_of(body : String) -> Answer {
  let json = @json.parse(body) catch { _ => Json::null() }
  let state = field(json, "state")
  {
    id: words(field(json, "id")),
    token: words(field(json, "token")),
    state: if state is Object(_) {
      Some(state_of(state))
    } else {
      None
    },
    lost: words(field(json, "lost")),
    target: field(json, "target"),
    runtime: field(json, "runtime"),
    error: words(field(json, "error")),
    ended: field(json, "ended") is True,
  }
}

///|
fn field(json : Json, key : String) -> Json {
  match json {
    Object(o) => o.get(key).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
fn number(json : Json) -> Double {
  match json {
    Number(n, ..) => n
    _ => 0
  }
}

///|
fn words(json : Json) -> String {
  match json {
    String(s) => s
    _ => ""
  }
}

///|
fn array(json : Json) -> Array[Json] {
  match json {
    Array(a) => a
    _ => []
  }
}
