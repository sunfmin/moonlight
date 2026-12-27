///|
/// One note to draw on its version's picture: where it is, in fractions
/// from the top left, a box when `width` and `height` are not 0, and its
/// number on the version.
priv struct Drawn {
  x : Double
  y : Double
  width : Double
  height : Double
  number : Int32
}

///|
/// A picture to draw on: its pixels as RGBA, eight bits each.
priv struct Canvas {
  width : Int32
  height : Int32
  pixels : FixedArray[Byte]
}

///|
/// The digits 0 to 9 in a bitmap of three columns by five rows: each row's
/// bits, the left column the highest.
let digit_rows : FixedArray[FixedArray[Int32]] = [
  [7, 5, 5, 5, 7],
  [2, 6, 2, 2, 7],
  [7, 1, 7, 4, 7],
  [7, 1, 7, 1, 7],
  [5, 5, 7, 1, 1],
  [7, 4, 7, 1, 7],
  [7, 4, 7, 5, 7],
  [7, 1, 1, 1, 1],
  [7, 5, 7, 5, 7],
  [7, 5, 7, 1, 7],
]

///|
/// The picture in `png` as RGBA, or none when it is no PNG.
fn Canvas::of(png : Bytes) -> Canvas? {
  let image = @png.decode(png, max_output=134217728) catch { _ => return None }
  let (width, height) = (image.width, image.height)
  let pixels = FixedArray::make(width * height * 4, b'\x00')
  let row = FixedArray::make(width * 4, b'\x00')
  for y in 0..<height {
    image.converter.rgba8(image.row(y), width, row.mut_view())
    row.blit_to(pixels, len=width * 4, dst_offset=y * width * 4)
  }
  Some({ width, height, pixels, })
}

///|
/// Paints the pixel at `x`, `y` in `colour`, when it is on the canvas.
fn Canvas::paint(
  self : Canvas,
  x : Int32,
  y : Int32,
  colour : (Byte, Byte, Byte),
) -> Unit {
  guard x >= 0 && y >= 0 && x < self.width && y < self.height else { return }
  let at = (y * self.width + x) * 4
  self.pixels[at] = colour.0
  self.pixels[at + 1] = colour.1
  self.pixels[at + 2] = colour.2
  self.pixels[at + 3] = b'\xff'
}

///|
/// Fills the rectangle from `x`, `y`, `w` wide and `h` high.
fn Canvas::fill(
  self : Canvas,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  colour : (Byte, Byte, Byte),
) -> Unit {
  for j in y..<(y + h) {
    for i in x..<(x + w) {
      self.paint(i, j, colour)
    }
  }
}

///|
let red : (Byte, Byte, Byte) = (b'\xcc', b'\x48', b'\x1d')

///|
let white : (Byte, Byte, Byte) = (b'\xff', b'\xff', b'\xff')

///|
/// Draws `number` as a label whose top left is at `x`, `y`: white digits
/// on the notes' red, `scale` pixels to a bitmap dot.
fn Canvas::label(
  self : Canvas,
  number : Int32,
  x : Int32,
  y : Int32,
  scale : Int32,
) -> Unit {
  let text = number.to_string()
  let w = (text.length() * 4 + 1) * scale
  let h = 7 * scale
  self.fill(x, y, w, h, red)
  for k, c in text {
    let rows = digit_rows[c.to_int() - '0'.to_int()]
    for r in 0..<5 {
      for col in 0..<3 {
        if (rows[r] >> (2 - col)) % 2 == 1 {
          self.fill(
            x + (1 + k * 4 + col) * scale,
            y + (1 + r) * scale,
            scale,
            scale,
            white,
          )
        }
      }
    }
  }
}

///|
/// Draws one note: a box's red frame with its number at the top left, or a
/// point's ring with its number beside it.
fn Canvas::draw(self : Canvas, note : Drawn) -> Unit {
  let unit = (self.width / 120).max(2)
  let x = (note.x * self.width.to_double()).to_int()
  let y = (note.y * self.height.to_double()).to_int()
  if note.width > 0 {
    let w = (note.width * self.width.to_double()).to_int()
    let h = (note.height * self.height.to_double()).to_int()
    let t = (unit / 2).max(2)
    self.fill(x, y, w, t, red)
    self.fill(x, y + h - t, w, t, red)
    self.fill(x, y, t, h, red)
    self.fill(x + w - t, y, t, h, red)
    self.label(note.number, x, y, unit)
    return
  }
  let r = unit * 4
  for j in -r..<=r {
    for i in -r..<=r {
      let d = i * i + j * j
      if d <= r * r && d >= (r - unit) * (r - unit) {
        self.paint(x + i, y + j, red)
      }
    }
  }
  self.label(note.number, x + r, y - r - 7 * unit, unit)
}

///|
/// The PNG of the canvas: eight bits, RGB when every pixel is solid, else
/// RGBA, each row filtered by whichever of PNG's filters leaves it the
/// smallest sum, as encoders commonly choose.
fn Canvas::png(self : Canvas) -> Bytes {
  let mut solid = true
  for i in 0..<(self.width * self.height) {
    if self.pixels[i * 4 + 3] != b'\xff' {
      solid = false
      break
    }
  }
  let channels = if solid { 3 } else { 4 }
  let stride = self.width * channels
  let raw = FixedArray::make((stride + 1) * self.height, b'\x00')
  let previous = FixedArray::make(stride, b'\x00')
  let current = FixedArray::make(stride, b'\x00')
  let trial = FixedArray::make(stride, b'\x00')
  for y in 0..<self.height {
    for x in 0..<self.width {
      for c in 0..<channels {
        current[x * channels + c] = self.pixels[(y * self.width + x) * 4 + c]
      }
    }
    let mut best = -1
    let mut kind = 0
    for f in 0..<5 {
      let sum = filter(f, current, previous, channels, trial)
      if best < 0 || sum < best {
        best = sum
        kind = f
      }
    }
    filter(kind, current, previous, channels, trial) |> ignore
    raw[y * (stride + 1)] = kind.to_byte()
    trial.blit_to(raw, len=stride, dst_offset=y * (stride + 1) + 1)
    current.blit_to(previous, len=stride)
  }
  let header = Buffer()
  header.write_uint_be(self.width.reinterpret_as_uint())
  header.write_uint_be(self.height.reinterpret_as_uint())
  header.write_bytesview(
    if solid {
      b"\x08\x02\x00\x00\x00"
    } else {
      b"\x08\x06\x00\x00\x00"
    },
  )
  let out = Buffer()
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  chunk(out, "IHDR", header.to_bytes())
  chunk(out, "IDAT", @zlib.compress(Bytes::from_array(raw[:])))
  chunk(out, "IEND", b"")
  out.to_bytes()
}

///|
/// Filters the row `row`, below `above`, with PNG filter `kind` (0 none, 1
/// sub, 2 up, 3 average, 4 Paeth) into `out`, and answers the sum of the
/// filtered bytes read as signed, the smaller the better to compress.
fn filter(
  kind : Int32,
  row : FixedArray[Byte],
  above : FixedArray[Byte],
  channels : Int32,
  out : FixedArray[Byte],
) -> Int32 {
  let mut sum = 0
  for i in 0..<row.length() {
    let a = if i >= channels { row[i - channels].to_int() } else { 0 }
    let b = above[i].to_int()
    let c = if i >= channels { above[i - channels].to_int() } else { 0 }
    let predicted = match kind {
      1 => a
      2 => b
      3 => (a + b) / 2
      4 => {
        let p = a + b - c
        let (pa, pb, pc) = ((p - a).abs(), (p - b).abs(), (p - c).abs())
        if pa <= pb && pa <= pc {
          a
        } else if pb <= pc {
          b
        } else {
          c
        }
      }
      _ => 0
    }
    let v = (row[i].to_int() - predicted) & 0xff
    out[i] = v.to_byte()
    sum += if v < 128 { v } else { 256 - v }
  }
  sum
}

///|
/// Writes one PNG chunk: its length, type, data and CRC.
fn chunk(out : Buffer, kind : String, data : Bytes) -> Unit {
  let typed = Buffer()
  for c in kind {
    typed.write_byte(c.to_int().to_byte())
  }
  typed.write_bytesview(data)
  let body = typed.to_bytes()
  out.write_uint_be(data.length().reinterpret_as_uint())
  out.write_bytesview(body)
  out.write_uint_be(crc32(body))
}

///|
/// The CRC-32 of `data`, as PNG checks each chunk.
fn crc32(data : Bytes) -> UInt32 {
  let mut crc = 0xFFFFFFFFU
  for b in data {
    crc = crc ^ b.to_uint()
    for _ in 0..<8 {
      crc = if (crc & 1) == 1 { (crc >> 1) ^ 0xEDB88320U } else { crc >> 1 }
    }
  }
  crc ^ 0xFFFFFFFFU
}

///|
/// The picture `png` with every note in `notes` drawn on it and numbered,
/// as the studio shows them: what an agent reads alongside the feedback.
/// None when `png` is no PNG.
fn draw_notes(png : Bytes, notes : Array[Drawn]) -> Bytes? {
  guard Canvas::of(png) is Some(canvas) else { return None }
  for note in notes {
    canvas.draw(note)
  }
  Some(canvas.png())
}
