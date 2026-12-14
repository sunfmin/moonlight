///|
/// A target of the profile, `{"platform", "deviceFamily"}`, as one key:
/// `ios/iphone`, or "" for none or a malformed one.
pub fn target_key(target : Json) -> String {
  match target {
    Object(t) if t.get("platform") is Some(String(p)) &&
      t.get("deviceFamily") is Some(String(f)) &&
      p != "" &&
      f != "" &&
      !p.contains("/") => "\{p}/\{f}"
    _ => ""
  }
}

///|
/// The profile's Target a key names, or `null` for "".
pub fn target_of_key(key : String) -> Json {
  match key.split("/").collect() {
    [p, f] if p != "" && f != "" =>
      { "platform": p.to_owned(), "deviceFamily": f.to_owned() }
    _ => Json::null()
  }
}

///|
fn field(o : Map[String, Json], key : String) -> Json {
  o.get(key).unwrap_or(Json::null())
}

///|
/// Equal in every field the profile defines for the type, in any key order.
fn same(a : Json, b : Json, fields : Array[String]) -> Bool {
  guard a is Object(x) && b is Object(y) else { return false }
  fields.iter().all(f => field(x, f) == field(y, f))
}

///|
let target_fields : Array[String] = ["platform", "deviceFamily", "accept"]

///|
let runtime_fields : Array[String] = [
  "platform", "deviceFamily", "environment", "osVersion",
]

///|
/// The profile's `accepts`: the environments the target's `accept` lists,
/// or device alone when it lists none (profile 1.3).
pub fn accepts(target : Json, environment : Json) -> Bool {
  match target {
    Object(t) if t.get("accept") is Some(Array(accepted)) =>
      accepted.contains(environment)
    Object(_) => environment == Json::string("device")
    _ => false
  }
}

///|
/// The profile's `satisfies`: a runtime of the target's platform and device
/// family on device, or of its platform in another family's compatibility
/// mode where the target accepts it (ADR 0008). A simulator or a virtual
/// machine never stands in, accepted or not.
pub fn satisfies(runtime : Json, target : Json) -> Bool {
  guard runtime is Object(r) && target is Object(t) else { return false }
  let environment = field(r, "environment")
  field(r, "platform") == field(t, "platform") &&
  accepts(target, environment) &&
  (match environment {
    String("device") => field(r, "deviceFamily") == field(t, "deviceFamily")
    String("compatibility") => true
    _ => false
  }) &&
  target_key(target) != ""
}

///|
fn number(o : Map[String, Json], key : String) -> Double? {
  match o.get(key) {
    Some(Number(n, ..)) => Some(n)
    _ => None
  }
}

///|
/// The profile's `verify`: "" when `capture` (a Capture: its `state`,
/// `pixelWidth` and `pixelHeight`) satisfies `target`, else the profile's
/// Reason, checked in the profile's order. `latest` is the latest state
/// known of the capture's session, when there is one.
pub fn verify(target : Json, capture : Json, latest? : Json) -> String {
  let state = match capture {
    Object(c) => field(c, "state")
    _ => Json::null()
  }
  guard state is Object(s) && s.get("observation") is Some(Object(o)) else {
    return "unknown-provenance"
  }
  let runtime = field(o, "runtime")
  if !same(field(o, "target"), target, target_fields) ||
    !satisfies(runtime, target) {
    return "target-mismatch"
  }
  guard capture is Object(c) &&
    number(c, "pixelWidth") is Some(pw) &&
    number(c, "pixelHeight") is Some(ph) &&
    number(o, "scale") is Some(scale) &&
    field(o, "bounds") is Object(bounds) &&
    number(bounds, "width") is Some(w) &&
    number(bounds, "height") is Some(h) &&
    (pw - w * scale).abs() < 1.0 &&
    (ph - h * scale).abs() < 1.0 else {
    return "inconsistent-observation"
  }
  if latest is Some(Object(l)) {
    let seen = field(l, "observation")
    guard field(l, "provider") == field(s, "provider") &&
      field(l, "session") == field(s, "session") &&
      seen is Object(lo) &&
      same(field(lo, "target"), field(o, "target"), target_fields) &&
      same(field(lo, "runtime"), runtime, runtime_fields) else {
      return "inconsistent-observation"
    }
    match (number(s, "frame"), number(l, "frame")) {
      (Some(frame), Some(newest)) if frame < newest =>
        return "stale-observation"
      _ => ()
    }
  }
  ""
}

///|
/// Why a version cannot stand for its target, in words, or "" when it can.
pub fn eligibility_label(reason : String) -> String {
  match reason {
    "" => ""
    "unknown-provenance" =>
      "没有平台来源（旧图或旧版提供方），只作历史"
    "target-mismatch" => "渲染它的宿主不是目标平台的真机"
    "inconsistent-observation" => "画面与提供方的观测不符"
    "stale-observation" => "画面早于会话的最新状态"
    "digest-mismatch" => "图片与提供方给出的摘要不符"
    "live-capture" => "现场标注或复制上下文时截取，只作历史"
    other => other
  }
}

///|
/// A platform or device family as its vendor writes it.
fn vendor(name : String) -> String {
  match name {
    "ios" => "iOS"
    "ipados" => "iPadOS"
    "macos" => "macOS"
    "android" => "Android"
    "iphone" => "iPhone"
    "ipad" => "iPad"
    "mac" => "Mac"
    "phone" => "手机"
    other => other
  }
}

///|
/// A target key in words: `iOS · iPhone`, or "未指定平台".
pub fn target_label(key : String) -> String {
  match key.split("/").collect() {
    [p, f] => "\{vendor(p.to_owned())} · \{vendor(f.to_owned())}"
    _ => "未指定平台"
  }
}

///|
/// The runtime and rendering facts of an observation, in words: the host,
/// how it runs the scene, scale, text category and limitations. "" without
/// one.
pub fn host_label(observation : Json) -> String {
  guard observation is Object(o) && field(o, "runtime") is Object(r) else {
    return ""
  }
  let text = (m : Map[String, Json], key : String) => {
    match m.get(key) {
      Some(String(s)) => s
      _ => ""
    }
  }
  let environment = match text(r, "environment") {
    "device" => "真机"
    "compatibility" => "兼容模式（不是真机）"
    "simulator" => "模拟器"
    "virtual-machine" => "虚拟机"
    other => other
  }
  let parts = [
    "\{vendor(text(r, "platform"))} \{text(r, "osVersion")}".trim().to_owned(),
    "\{vendor(text(r, "deviceFamily"))} \{environment}",
  ]
  if number(o, "scale") is Some(scale) {
    let whole = scale == scale.floor()
    parts.push(
      (if whole { scale.to_int().to_string() } else { scale.to_string() }) +
      "×",
    )
  }
  let category = text(o, "textCategory")
  if category != "" {
    parts.push("文字 \{category}")
  }
  match o.get("limitations") {
    Some(Array(ls)) if !ls.is_empty() =>
      parts.push(
        "近似：" +
        ls
        .map(l => {
          match l {
            String(s) => s
            _ => ""
          }
        })
        .join("、"),
      )
    _ => ()
  }
  parts.join(" · ")
}

///|
/// Why no verdict can be asked or given about `subject`, or "" when one can:
/// a visual or flow subject needs a target, since only a version observed,
/// or a flow replayed, on that target's own host stands for it (ADR 0007).
pub fn evidence_required(subject : Json) -> String {
  match subject {
    Object(o) if o.get("target") is None =>
      match o.get("kind") {
        Some(String("visual")) =>
          "这张图没有平台来源，只作历史：请在目标平台的宿主上重新截取后再请求认可"
        Some(String("flow")) =>
          "这个流程请求没有目标平台，只作历史：请用 trot-cli explore --target 绑定流程，并在目标平台的宿主上重放后再请求认可"
        _ => ""
      }
    _ => ""
  }
}

///|
/// The PNG, the SceneState and the digest of the profile's Capture, as JSON,
/// or `None` when it is not one. The digest is "" when it gives none.
pub fn capture_parts(capture : Json) -> (Bytes, Json, String)? {
  guard capture is Object(c) &&
    c.get("state") is Some(Object(_) as state) &&
    c.get("image") is Some(String(image)) else {
    return None
  }
  let png = @base64.decode(image) catch { _ => return None }
  let digest = match c.get("digest") {
    Some(String(d)) => d
    _ => ""
  }
  Some((png, state, digest))
}

///|
/// The observation a SceneState carries, kept as text or not, else `null`.
pub fn observation_of(state : Json) -> Json {
  let state = match state {
    String(text) => @json.parse(text) catch { _ => Json::null() }
    other => other
  }
  match state {
    Object(s) => s.get("observation").unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
/// The environment of the runtime an observation names, `device`,
/// `compatibility`, `simulator` or `virtual-machine`, or "" without one.
pub fn environment_of(observation : Json) -> String {
  match observation {
    Object(o) if o.get("runtime") is Some(Object(r)) &&
      r.get("environment") is Some(String(e)) => e
    _ => ""
  }
}
