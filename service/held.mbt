///|
/// How many frames are held at most: past it the oldest goes, left by a
/// browser that was closed on its notes.
let holding : Int32 = 64

///|
/// Where the store at `db` holds the frames the owner marked, a file each,
/// so that a server swapped for another version has them still (ADR 0018).
fn held_dir(db : String) -> String {
  "\{Images::beside(db).dir}/held"
}

///|
/// Holds `frame`, and answers the id that names it: as hard to guess as a
/// session's token, after the time, so that ids sort by age.
pub async fn hold(db : String, frame : @live.Held) -> String {
  let id = "\{@env.now()}-\{@live.token()}"
  keep_held(db, id, frame)
  let dir = held_dir(db)
  let held = @fs.readdir(dir, sort=true).filter(f => f.has_suffix(".json"))
  for i in 0..<(held.length() - holding) {
    @fs.remove("\{dir}/\{held[i]}", allow_missing=true)
  }
  id
}

///|
/// Keeps `frame` as what `id` holds.
pub async fn keep_held(db : String, id : String, frame : @live.Held) -> Unit {
  let text = @utf8.encode(frame.text())
  write_atomically("\{held_dir(db)}/\{id}.json", text)
}

///|
/// The frame held as `id`, none for an id that names none.
pub async fn held(db : String, id : String) -> @live.Held? {
  guard is_held(id) else { return None }
  let text = @fs.read_text("\{held_dir(db)}/\{id}.json") catch {
    _ => return None
  }
  @live.Held::of(text)
}

///|
/// Lets the frame held as `id` go.
pub async fn release(db : String, id : String) -> Unit {
  guard is_held(id) else { return }
  @fs.remove("\{held_dir(db)}/\{id}.json", allow_missing=true)
}

///|
/// Whether `id` is one `hold` makes, so no path is made of anything else.
fn is_held(id : String) -> Bool {
  id != "" &&
  id
  .iter()
  .all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || c == '-')
}
