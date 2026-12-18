///|
async test "db export leaves out the host's paths: a source's root and origin, a delivery's origin, an agent's session" {
  @scratch.with_dir("export", dir => {
    let db = dir + "/store.db"
    let store = @db.open(db, migrations=@core.migrations)
    store.write(dry_run=false, tx => {
      for
        sql in [
          "INSERT INTO submissions(id,project) VALUES (1,'Sky')", "INSERT INTO versions(id,submission,screen,revision,digest) VALUES (1,1,'Lake',1,'lake')",
          "INSERT INTO annotations(id,version,x,y,body,token) VALUES (1,1,0,0,'first','a')",
          "INSERT INTO deliveries(annotation,checkout,origin) VALUES (1,'atlas','example.invalid/atlas')",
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
    let delivery = row("deliveries")
    assert_eq(delivery.get("checkout"), Some(Json::string("atlas")))
    assert_eq(delivery.get("origin"), None)
    let entry = row("entries")
    assert_eq(entry.get("text"), Some(Json::string("Lift it")))
    assert_eq(entry.get("session"), None)
  })
}
