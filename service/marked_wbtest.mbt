///|
/// The colour of the pixel at `x`, `y` of a decoded RGBA picture.
fn pixel(png : Bytes, x : Int32, y : Int32) -> (Int32, Int32, Int32) raise {
  guard Canvas::of(png) is Some(c) else { fail("not a PNG") }
  let at = (y * c.width + x) * 4
  (c.pixels[at].to_int(), c.pixels[at + 1].to_int(), c.pixels[at + 2].to_int())
}

///|
test "the marked picture draws a box's frame and a point's ring in the notes' red, numbered, and leaves the rest" {
  let blank : Canvas = {
    width: 240,
    height: 400,
    pixels: FixedArray::make(240 * 400 * 4, b'\xff'),
  }
  let png = blank.png()
  assert_eq(pixel(png, 10, 10), (255, 255, 255))
  let notes : Array[Drawn] = [
    { x: 0.5, y: 0.5, width: 0, height: 0, number: 1, },
    { x: 0.25, y: 0.25, width: 0.5, height: 0.125, number: 2, },
  ]
  guard draw_notes(png, notes) is Some(drawn) else { fail("not drawn") }
  guard Canvas::of(drawn) is Some(c) else { fail("not a PNG") }
  assert_eq((c.width, c.height), (240, 400))
  // The box's frame, at its edges; inside it, the picture as it was.
  assert_eq(pixel(drawn, 120, 100), (0xcc, 0x48, 0x1d))
  assert_eq(pixel(drawn, 179, 120), (0xcc, 0x48, 0x1d))
  assert_eq(pixel(drawn, 120, 120), (255, 255, 255))
  // The point's ring is around it, its centre left as it was.
  assert_eq(pixel(drawn, 120, 200), (255, 255, 255))
  assert_eq(pixel(drawn, 120 + 7, 200), (0xcc, 0x48, 0x1d))
  // The box's number: a red label with white dots at its top left.
  assert_eq(pixel(drawn, 61, 101), (0xcc, 0x48, 0x1d))
  assert_eq(pixel(drawn, 62, 102), (255, 255, 255))
  // Nothing is drawn where no note is.
  assert_eq(pixel(drawn, 10, 390), (255, 255, 255))
}

///|
test "a note's place says in words where it is" {
  inspect(
    @review.place(0.25, 0.5, 0, 0),
    content="the point 25% across and 50% down the image",
  )
  inspect(
    @review.place(0.1, 0.2, 0.5, 0.25),
    content="the box from 10% across and 20% down the image, 50% of its width wide and 25% of its height high",
  )
}

///|
test "each row of a written PNG is filtered the way that leaves the least to compress" {
  // Eight opaque pixels a row, their red rising, every row the same.
  let pixels = FixedArray::make(8 * 4 * 4, b'\xff')
  for y in 0..<4 {
    for x in 0..<8 {
      pixels[(y * 8 + x) * 4] = (x * 16).to_byte()
    }
  }
  let png = ({ width: 8, height: 4, pixels, } : Canvas).png()
  // The one IDAT follows the signature and IHDR, 33 bytes in.
  let length = (png[33].to_int() << 24) |
    (png[34].to_int() << 16) |
    (png[35].to_int() << 8) |
    png[36].to_int()
  let raw = @zlib.decompress(png[41:41 + length])
  // Each row is its filter's byte, then 8 RGB pixels: the first row by
  // its left neighbour (sub), the rest by the row above (up).
  assert_eq([raw[0], raw[25], raw[50], raw[75]], [
    b'\x01', b'\x02', b'\x02', b'\x02',
  ])
}
