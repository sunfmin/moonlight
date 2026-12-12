import assert from 'node:assert/strict'

// Measure the transformed path itself, so asymmetric artwork fails even
// when its SVG viewport is perfectly centred.
export async function centers(page,width) {
  for(const selector of ['.prev','.next','.draft']) {
    const [dx,dy]=await page.locator(selector).evaluate(el=>{
      const outer=el.getBoundingClientRect()
      const inner=el.querySelector('path').getBoundingClientRect()
      return [(inner.left+inner.right-outer.left-outer.right)/2,
              (inner.top+inner.bottom-outer.top-outer.bottom)/2]
    })
    assert.ok(Math.max(Math.abs(dx),Math.abs(dy))<=0.5,
      [width,selector,dx,dy].join(' '))
    console.log(width,selector,'dx',dx,'dy',dy)
  }
}

export async function mark(page) {
  const box=await page.locator('.paper.active img').boundingBox()
  const x=box.x+box.width*.34, y=box.y+box.height*.59
  if (await page.evaluate(()=>navigator.maxTouchPoints>0)) await page.touchscreen.tap(x,y)
  else await page.mouse.click(x,y)
  await page.waitForSelector('.draft')
  const pin=await page.locator('.draft').boundingBox()
  assert(Math.abs(pin.x+pin.width/2-x)<=1 && Math.abs(pin.y+pin.height/2-y)<=1)
}

export async function anchored(page) {
  const box=await page.locator('.paper.active img').boundingBox()
  const pin=await page.locator('.paper.active .pin').boundingBox()
  assert(Math.abs((pin.x+pin.width/2-box.x)/box.width-.34)<.01)
  assert(Math.abs((pin.y+pin.height/2-box.y)/box.height-.59)<.01)
}
