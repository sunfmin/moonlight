///|
/// Why an original was not served or written: its file is missing, or its
/// bytes no longer have the SHA-256 its version records. Never served.
priv suberror Unverified {
  Unverified(String)
}

///|
/// The width of a thumbnail, in pixels: the one size made (ADR 0011).
let thumbnail_width : Int32 = 480

///|
/// The image files beside the store at `db`: each original at
/// `<dir>/images/<first 2 hex>/<sha256>.png`, each thumbnail at
/// `<dir>/thumbs/<first 2 hex>/<sha256>.w480.png`, `<dir>` the store's
/// directory. A store elsewhere has images of its own (ADR 0011).
priv struct Images {
  dir : String
}

///|
fn Images::beside(db : String) -> Images {
  let dir = match db.rev_find("/") {
    Some(0) => "/"
    Some(i) => db[:i].to_owned()
    None => "."
  }
  { dir, }
}

///|
/// Whether `digest` is a SHA-256 as versions record it: 64 lower-case hex
/// digits, so no path is ever made of anything else.
fn is_digest(digest : String) -> Bool {
  digest.length() == 64 &&
  digest.iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
}

///|
fn Images::original_path(self : Images, digest : String) -> String {
  "\{self.dir}/images/\{digest[:2]}/\{digest}.png"
}

///|
fn Images::thumbnail_path(self : Images, digest : String) -> String {
  "\{self.dir}/thumbs/\{digest[:2]}/\{digest}.w\{thumbnail_width}.png"
}

///|
/// The SHA-256 of `bytes`, in hex, as a version records it.
fn sha256_hex(bytes : Bytes) -> String {
  hex(@crypto.sha256(bytes))
}

///|
/// Keeps the shot's original and its thumbnail, each written to a temporary
/// file and renamed into place, so a file present is whole. An original
/// already there with the shot's digest is reused; one whose bytes differ
/// is replaced. Called before the version that names it commits.
async fn Images::keep(self : Images, shot : Shot) -> Unit {
  let original = self.original_path(shot.digest)
  let kept = (@fs.read_binary(original) catch { _ => b"" }) |> sha256_hex
  if kept != shot.digest {
    write_atomically(original, shot.bytes)
  }
  let thumbnail = self.thumbnail_path(shot.digest)
  if !@fs.exists(thumbnail) {
    write_atomically(thumbnail, shot.thumbnail)
  }
}

///|
/// Writes `bytes` to `path`, its directory made: to a temporary file beside
/// it, renamed into place.
async fn write_atomically(path : String, bytes : Bytes) -> Unit {
  let i = path.rev_find("/").unwrap_or(0)
  @fs.mkdir(path[:i].to_owned(), recursive=true, allow_existing=true)
  let suffix = hex(@env.rand(8).unwrap_or(b"").to_fixedarray())
  let temporary = "\{path}.\{suffix}.tmp"
  @fs.write_binary(temporary, bytes, create_mode=CreateNew, permission=0o644)
  errdefer (@fs.remove(temporary) catch { _ => () })
  @fs.rename(temporary, path)
}

///|
/// The original of `digest`, its SHA-256 recomputed: a file missing or
/// changed is refused `Unverified`, naming `what` it is the picture of and
/// the file, and never answered.
async fn Images::original(
  self : Images,
  digest : String,
  what : String,
) -> Bytes {
  guard is_digest(digest) else { raise Unverified("\{what}: no such image") }
  let path = self.original_path(digest)
  let bytes = @fs.read_binary(path) catch {
    _ => raise Unverified("\{what}: its original \{path} is missing")
  }
  guard sha256_hex(bytes) == digest else {
    raise Unverified(
      "\{what}: its original \{path} no longer has the SHA-256 it was kept with",
    )
  }
  bytes
}

///|
/// The thumbnail of `digest`, a preview and not verified; one missing is
/// made from the verified original and kept, so deleting `thumbs/` is never
/// a migration.
async fn Images::thumbnail(
  self : Images,
  digest : String,
  what : String,
) -> Bytes {
  guard is_digest(digest) else { raise Unverified("\{what}: no such image") }
  let path = self.thumbnail_path(digest)
  if (Some(@fs.read_binary(path)) catch { _ => None }) is Some(bytes) {
    return bytes
  }
  let original = self.original(digest, what)
  guard Canvas::of(original) is Some(canvas) else {
    raise Unverified("\{what}: its original is not a PNG")
  }
  let bytes = thumbnail_of(original, canvas)
  write_atomically(path, bytes)
  bytes
}

///|
/// The thumbnail of the PNG `png`, decoded as `canvas`: scaled to the
/// thumbnail's width, or `png` itself when it is no wider.
fn thumbnail_of(png : Bytes, canvas : Canvas) -> Bytes {
  if canvas.width <= thumbnail_width {
    png
  } else {
    canvas.scaled(thumbnail_width).png()
  }
}

///|
/// The canvas scaled to `width`, its height in proportion: each pixel the
/// mean of the source pixels it covers.
fn Canvas::scaled(self : Canvas, width : Int32) -> Canvas {
  let height = (self.height.to_int64() *
    width.to_int64() /
    self.width.to_int64())
    .to_int()
    .max(1)
  let pixels = FixedArray::make(width * height * 4, b'\x00')
  let sums = FixedArray::make(width * 4, 0)
  let counts = FixedArray::make(width, 0)
  let mut y0 = 0
  for y in 0..<height {
    let y1 = ((y + 1).to_int64() * self.height.to_int64() / height.to_int64()).to_int()
    sums.fill(0)
    counts.fill(0)
    for sy in y0..<y1 {
      let row = sy * self.width * 4
      for sx in 0..<self.width {
        let x = sx * width / self.width
        let at = row + sx * 4
        for c in 0..<4 {
          sums[x * 4 + c] += self.pixels[at + c].to_int()
        }
        counts[x] += 1
      }
    }
    for x in 0..<width {
      let n = counts[x].max(1)
      for c in 0..<4 {
        pixels[(y * width + x) * 4 + c] = (sums[x * 4 + c] / n).to_byte()
      }
    }
    y0 = y1
  }
  { width, height, pixels, }
}
