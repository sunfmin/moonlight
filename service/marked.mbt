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
/// The PNG of the canvas: RGBA, eight bits, each row unfiltered.
fn Canvas::png(self : Canvas) -> Bytes {
  let stride = self.width * 4
  let raw = FixedArray::make((stride + 1) * self.height, b'\x00')
  for y in 0..<self.height {
    self.pixels.blit_to(
      raw,
      len=stride,
      src_offset=y * stride,
      dst_offset=y * (stride + 1) + 1,
    )
  }
  let header = Buffer()
  header.write_uint_be(self.width.reinterpret_as_uint())
  header.write_uint_be(self.height.reinterpret_as_uint())
  header.write_bytesview(b"\x08\x06\x00\x00\x00")
  let out = Buffer()
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  chunk(out, "IHDR", header.to_bytes())
  chunk(out, "IDAT", @zlib.compress(Bytes::from_array(raw[:])))
  chunk(out, "IEND", b"")
  out.to_bytes()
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
/// as the studio shows them: what a worker reads where the feedback is.
/// None when `png` is no PNG.
fn draw_notes(png : Bytes, notes : Array[Drawn]) -> Bytes? {
  guard Canvas::of(png) is Some(canvas) else { return None }
  for note in notes {
    canvas.draw(note)
  }
  Some(canvas.png())
}
