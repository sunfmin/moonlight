///|
async test "db export leaves out the host's paths: a source's root and origin and an agent's session" {
  @scratch.with_dir("export", dir => {
    let db = dir + "/store.db"
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      for
        sql in [
          "INSERT INTO submissions(id,project) VALUES (1,'Sky')", "INSERT INTO versions(id,submission,screen,revision,digest) VALUES (1,1,'Lake',1,'lake')",
          "INSERT INTO annotations(id,version,x,y,body,token) VALUES (1,1,0,0,'first','a')",
          "INSERT OR REPLACE INTO sources(project,root,origin) VALUES ('Sky','/Users/someone/sky','example.invalid/sky')",
          "INSERT INTO discussions(id,version,marks) VALUES (1,1,'[]')", "INSERT INTO entries(discussion,kind,text,agent,session) VALUES (1,'decision','Lift it','claude-code','/Users/someone/session.jsonl')",
        ] {
        tx.execute(sql, [])
      }
    })
    |> ignore
    store.close()
    guard handle(Db(Export), db~) is Exported(store~) &&
      @json.parse(store) is Object(o) &&
      o.get("tables") is Some(Object(tables)) else {
      fail("no tables exported")
    }
    let row = (table : String) => {
      guard tables.get(table) is Some(Array([Object(row)])) else {
        fail("\{table}: not one row")
      }
      row
    }
    let source = row("sources")
    assert_eq(source.get("project"), Some(Json::string("Sky")))
    assert_eq((source.get("root"), source.get("origin")), (None, None))
    assert_eq(tables.get("deliveries"), None)
    assert_eq(tables.get("bindings"), None)
    let entry = row("entries")
    assert_eq(entry.get("text"), Some(Json::string("Lift it")))
    assert_eq(entry.get("session"), None)
  })
}

///|
async test "an older project never borrows a repository by name or retries a stranded issue" {
  with_dir((_, db) => {
    let old = @db.open(db, migrations=@core.migrations[:3].to_owned())
    old.write(dry_run=false, tx => {
      for
        sql in [
          "INSERT INTO submissions(id,project) VALUES(1,'Sky')", "INSERT INTO versions(id,submission,screen,revision,digest) VALUES(1,1,'Lake',1,'lake')",
          "INSERT INTO bindings VALUES('Sky','Sky')", "INSERT INTO annotations(id,version,x,y,body,token) VALUES(1,1,0,0,'Move up','first')",
          "INSERT INTO deliveries(annotation,checkout,attempt,target,failure) VALUES(1,'Sky',2,17,'timeout')",
        ] {
        tx.execute(sql, [])
      }
    })
    |> ignore
    old.close()
    let request = @core.Request::FeedbackPlan(project="Sky")
    guard handle(request, db~) is Plan(text~) else {
      fail("no plan for the old note")
    }
    assert_true(text.contains("moonlight handle 1 OUTCOME"))
    assert_eq(handle(request, db~), Plan(text~))
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let (root, routes) = store.read(tx => {
      let routes = tx.query(
        "SELECT name FROM sqlite_master WHERE name IN ('bindings','deliveries')",
        [],
      )
      (root_of(tx, "Sky"), routes.length())
    })
    assert_eq((root, routes), ("", 0))
    assert_eq(library_of(db)[0].annotations[0].text, "Move up")
  })
}

///|
async test "migrating keeps every pending, failed, closed and answered note with its replies and discussion" {
  with_dir((_, db) => {
    let old = @db.open(db, migrations=@core.migrations[:11].to_owned())
    let (uuid, _) = old.write(dry_run=false, tx => {
      for
        sql in [
          "INSERT INTO submissions(id,project) VALUES(1,'Sky')", "INSERT INTO versions(id,submission,screen,revision,digest) VALUES(1,1,'Lake',1,'lake')",
          "INSERT INTO sources(project,root,origin,mode) VALUES('Sky','/sky','example.invalid/sky','manual')",
          "INSERT INTO bindings VALUES('Sky','sky')", "INSERT INTO annotations(id,version,x,y,width,height,body,token,saved) VALUES (1,1,0.1,0.2,0.3,0.4,'pending','a','kept'),(2,1,0,0,0,0,'failed','b',''),(3,1,0,0,0,0,'closed','c',''),(4,1,0,0,0,0,'answered','d','')",
          "INSERT INTO deliveries(annotation,checkout,issue,failure,progress) VALUES (1,'sky',0,'',''),(2,'sky',0,'timeout',''),(3,'sky',7,'','closed'),(4,'sky',8,'','working')",
          "INSERT INTO events(annotation,state,detail) VALUES(1,'pending',''),(2,'failed','timeout')",
          "UPDATE annotations SET response='First reply' WHERE id=4", "UPDATE annotations SET response='Last reply' WHERE id=4",
          "INSERT INTO discussions(id,version,marks) VALUES(1,1,'[]')", "INSERT INTO entries(discussion,kind,text,agent,annotation) VALUES(1,'feedback','closed','moonlight',3)",
        ] {
        tx.execute(sql, [])
      }
      identity(tx)
    })
    old.close()
    guard library_of(db) is [v] &&
      v.annotations is [first, second, third, fourth] &&
      v.discussions is [discussion] else {
      fail("missing migrated feedback")
    }
    assert_eq(v.annotations.map(n => (n.id, n.text, n.status)), [
      (1, "pending", "local"),
      (2, "failed", "local"),
      (3, "closed", "local"),
      (4, "answered", "handled"),
    ])
    assert_eq(
      (first.x, first.y, first.width, first.height),
      (0.1, 0.2, 0.3, 0.4),
    )
    assert_eq(first.saved, "kept")
    assert_true(first.events.is_empty() && second.events.is_empty())
    assert_eq(discussion.entries[0].annotation, third.id)
    assert_eq(fourth.response, "Last reply")
    assert_eq(fourth.events.map(e => e.detail), ["First reply", "Last reply"])
    guard handle(FeedbackPlan(project="Sky"), db~) is Plan(text~) else {
      fail("no plan after migration")
    }
    for id in [1, 2, 3] {
      assert_true(text.contains("moonlight handle \{id} "))
    }
    assert_false(text.contains("moonlight handle 4 "))
    assert_true(
      handle(Handle(id="1", response="Done", dry_run=false), db~, expected=uuid)
      is Receipt(..),
    )
    assert_eq(library_of(db)[0].annotations[0].response, "Done")
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    assert_eq(store.read(tx => root_of(tx, "Sky")), "/sky")
  })
}
