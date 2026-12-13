import {createHash} from "node:crypto"
// Draw a fictional trail log in the test browser. No network or sample files.
export async function screenshot(page, index) {
  const url = await page.evaluate(i => {
    const canvas = document.createElement('canvas')
    canvas.width = 480
    canvas.height = 820
    const c = canvas.getContext('2d')
    const [sky, hill, forest] = [
      ['#f2cf9e','#d5825a','#683b47'],
      ['#cdddea','#7191ac','#263655'],
      ['#dae2c1','#77a38d','#174941']
    ][i%3]
    function block(color,x,y,w,h) {
      c.fillStyle=color
      c.fillRect(x,y,w,h)
    }
    function type(face,text,x,y) {
      c.font=face
      c.fillStyle=forest
      c.fillText(text,x,y)
    }
    block('#fffdf7',0,0,480,820)
    type('bold 19px Georgia','Fieldbook',32,50)
    type('16px Georgia','No. 0'+(i+1),392,50)
    block(sky,22,87,436,420)
    c.beginPath()
    c.arc(320-54*(i%4),205,60,0,Math.PI*2)
    c.fillStyle='#fffae1'
    c.fill()
    for(let layer=0;layer<3;layer++) {
      for(let x=0;x<436;x++) {
        const y=300+layer*73+Math.sin(x/86+i+layer*1.5)*51+12*Math.cos(x/41+layer)
        block([hill,forest,'#fffdf7'][layer],22+x,y,1,520-y)
      }
    }
    type('17px Georgia','TRAIL  /  '+(i+1),32,565)
    type('44px Georgia',['Cedar Lake','South Ridge','Pine Valley','West Cape'][i%4],32,630)
    type('21px Georgia',(4+i)+' km     '+(315+i*82)+' m ascent',32,675)
    block(forest,32,720,416,62)
    c.fillStyle='white'
    c.fillText('Open map',192,758)
    return canvas.toDataURL()
  },index)
  return Buffer.from(url.split(',')[1],'base64')
}

// A capture of the profile, as a provider's Capture answers it: `png` drawn
// on `runtime` at scale 2, for the session's `target`, null for none.
export function captured(png,{runtime={platform:'ios',deviceFamily:'iphone',environment:'device',osVersion:'26.2'},
  target={platform:'ios',deviceFamily:'iphone'},scenario='',variant=''}={}) {
  const [pixelWidth,pixelHeight]=[png.readUInt32BE(16),png.readUInt32BE(20)]
  const observation={...(target?{target}:{}),runtime,textCategory:'large',
    bounds:{x:0,y:0,width:pixelWidth/2,height:pixelHeight/2},scale:2,limitations:[]}
  return JSON.stringify({state:{provider:'tide-xcode',session:'s1',scenario,variant,generation:1,revision:1,frame:1,observation},
    image:png.toString('base64'),digest:'sha256:'+createHash('sha256').update(png).digest('hex'),pixelWidth,pixelHeight})
}
