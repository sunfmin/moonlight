///|
/// 0 has made no attempt, -1 is filing, a positive target is commenting.
/// Persist the destination before starting the subprocess, outside its lifetime.
fn Job::attempt(j : Job, store : @db.Store, target : Int32) -> Unit raise {
  store.write(dry_run=false, tx => {
    tx.execute("UPDATE deliveries SET target=? WHERE annotation=?", [
      Int(target),
      Int(j.id),
    ])
  })
  |> ignore
}

///|
async fn Job::deliver(
  j : Job,
  store : @db.Store,
  path : String,
) -> (Int32, String) {
  // A tracker can be replaced between enqueue and retry. Never follow a
  // reused name into another repository, even after a manual rebind.
  if j.origin != "" {
    let entries = checkouts()
    guard entries.filter(c => c.name == j.checkout) is [entry] &&
      entry.repository() is Some(repo) &&
      repo.key == j.origin else {
      raise Local(
        "原投递目标缺失或已更改，请恢复原 checkout 后重试",
      )
    }
  }
  if j.target != 0 && j.recover() is Some(number) {
    return (number, if j.target > 0 { "appended" } else { "created" })
  }
  let candidates = store.read(tx => {
    tx.query(
      (
        #|SELECT DISTINCT issue FROM deliveries d JOIN annotations a ON a.id=d.annotation
        #|JOIN history h ON h.id=a.version WHERE project=? AND checkout=? AND issue>0 ORDER BY issue DESC
      ),
      [Text(j.project), Text(j.checkout)],
    )
  })
  let message = j.message(path)
  for row in candidates {
    let number = row.int(0)
    j.attempt(store, number)
    let result = issue([
      "comment",
      j.checkout,
      number.to_string(),
      message,
      "--unless-landing",
    ]) catch {
      Refusal("closed" | "landing" | "waiting_for_human") => continue
      e => raise e
    }
    guard result is Object(o) && o.get("delivery") is Some(String(_)) else {
      raise Refusal("invalid")
    }
    return (number, "appended")
  }
  j.attempt(store, -1)
  // A sibling may already be waiting to join this issue. Resolve a lost
  // add result before the next job chooses a destination.
  let number = j.file(message) catch {
    e =>
      match j.recover_filing() {
        Some(number) => number
        None => raise e
      }
  }
  (number, "created")
}

///|
async fn drain(store : @db.Store, path : String) -> Unit {
  let jobs : Array[Job] = store.read(tx => {
    let uuid = identity(tx)
    tx
    .query(
      (
        #|SELECT annotation,checkout,deliveries.target,project,origin,x,y,width,height FROM deliveries JOIN annotations a ON annotation=a.id
        #|JOIN history h ON h.id=a.version WHERE issue=0 AND failure='' ORDER BY annotation
      ),
      [],
    )
    .map(row => {
      id: row.int(0),
      checkout: row.text(1),
      target: row.int(2),
      project: row.text(3),
      origin: row.text(4),
      uuid,
      place: @review.place(
        row.double(5),
        row.double(6),
        row.double(7),
        row.double(8),
      ),
    })
  })
  for j in jobs {
    let (number, action) = j.deliver(store, path) catch {
      error => {
        let why = match error {
          Local(reason) => reason
          Unavailable => "Factorium 命令不可用或超时"
          Refusal("ambiguous") => "无法确认工单归属"
          Refusal("guarded") => "Factorium 权限不足"
          Refusal(_) => "Factorium 拒绝请求，请检查项目绑定"
          _ => "未能确认 Factorium 回执"
        }
        store.write(dry_run=false, tx => {
          tx.execute("UPDATE deliveries SET failure=? WHERE annotation=?", [
            Text(why),
            Int(j.id),
          ])
          event(tx, j.id, "failed", detail=why)
        })
        |> ignore
        continue
      }
    }
    store.write(dry_run=false, tx => {
      tx.execute("UPDATE deliveries SET issue=?,action=? WHERE annotation=?", [
        Int(number),
        Text(action),
        Int(j.id),
      ])
      event(tx, j.id, action, detail="\{j.checkout} #\{number}")
    })
    |> ignore
  }
}

///|
/// Project only allowlisted fields from issues the store itself linked.
async fn track(store : @db.Store) -> Unit {
  let links = store.read(tx => {
    tx.query(
      "SELECT DISTINCT checkout,issue FROM deliveries WHERE issue>0 AND progress<>'closed'",
      [],
    )
  })
  for row in links {
    let checkout = row.text(0)
    let number = row.int(1)
    let t : Ticket = @json.from_json(
      issue(["show", checkout, number.to_string(), "--brief"]),
    ) catch {
      _ => continue
    }
    guard t.checkout == checkout &&
      t.number == number &&
      t.status
      is ("ready"
      | "working"
      | "landing"
      | "parked"
      | "waiting_for_human"
      | "closed") else {
      continue
    }
    let worker = match t.worker {
      String(name) if name
        .iter()
        .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_')) =>
        name
      _ => ""
    }
    store.write(dry_run=false, tx => {
      for
        r in tx.query(
          (
            #|UPDATE deliveries SET progress=?,worker=? WHERE checkout=? AND issue=?
            #|AND (progress<>? OR worker<>?) RETURNING annotation
          ),
          [
            Text(t.status),
            Text(worker),
            Text(checkout),
            Int(number),
            Text(t.status),
            Text(worker),
          ],
        ) {
        event(tx, r.int(0), t.status, detail=worker)
      }
    })
    |> ignore
  }
}

///|
/// One pump per canonical store, across servers. SQLite transactions never
/// span an external command. A stopped server releases the advisory lock.
pub async fn pump(db : String) -> Unit {
  opened(db, store => {
    let path = @fs.realpath(db)
    let lock = store_lock(path, suffix=".delivery")
    defer lock.close()
    let mut ticks = 0
    while true {
      drain(store, path)
      if ticks % 6 == 0 {
        track(store)
      }
      ticks += 1
      @async.sleep(500)
    }
  })
}
