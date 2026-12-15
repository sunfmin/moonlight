///|
/// The originals the studio needs next, by digest, none of them arrived: the
/// version opened and the one compared beside it, and only once those are
/// here, the next and the previous, so nothing competes with the picture
/// the owner asked for (ADR 0014).
fn needed(s : Model) -> Array[String] {
  let rows = shown(s)
  guard s.focus is Some(id) && rows.search_by(v => v.id == id) is Some(i) else {
    return []
  }
  let missing = (versions : Array[@review.Version]) => {
    let digests = []
    for v in versions {
      if !s.arrived.contains(v.digest) && !digests.contains(v.digest) {
        digests.push(v.digest)
      }
    }
    digests
  }
  let opened = [rows[i]]
  if s.compare && previous(s, rows[i]) is Some(p) {
    opened.push(p)
  }
  let first = missing(opened)
  guard first.is_empty() else { return first }
  let n = rows.length()
  missing([rows[beside(i, n, 1)], rows[beside(i, n, -1)]])
}

///|
/// Fetches what the studio needs next and gives up what it no longer does;
/// a fetch in flight that is still needed goes on.
fn fetch_originals(s : Model, send : @cmd.Emit[Msg]) -> (Model, @cmd.Cmd) {
  let digests = needed(s)
  guard digests != s.fetching else { return (s, @cmd.none) }
  let cmds = [
    @cmd.custom_cmd(_ => keep_fetching(FixedArray::from_array(digests))),
  ]
  for digest in digests {
    if !s.fetching.contains(digest) {
      cmds.push(
        @cmd.perform(
          done => if done { send(Arrived(digest)) } else { @cmd.none },
          () => fetch_original(digest).wait() catch { _ => true },
        ),
      )
    }
  }
  ({ ..s, fetching: digests, }, @cmd.batch(cmds))
}

///|
/// Loads an original into the browser's cache. Ahead of the rail's
/// thumbnails, which would else hold every connection. True once it is there or
/// cannot be, when the page shows it as broken; false once given up.
extern "js" fn fetch_original(digest : String) -> @js.Promise[Bool] =
  #| digest => new Promise(resolve => {
  #|   const held = globalThis.moonOriginals ??= new Map(), img = new Image()
  #|   const end = done => {
  #|     img.onload = img.onerror = null
  #|     held.delete(digest)
  #|     resolve(done)
  #|   }
  #|   held.set(digest, () => { end(false); img.src = '' })
  #|   img.onload = img.onerror = () => end(true)
  #|   img.fetchPriority = 'high'
  #|   img.src = '/image/' + digest
  #| })

///|
/// Gives up every original in flight but `digests`.
extern "js" fn keep_fetching(digests : FixedArray[String]) -> Unit =
  #| digests => {
  #|   for (const [digest, stop] of [...globalThis.moonOriginals || []])
  #|     if (!digests.includes(digest)) stop()
  #| }
