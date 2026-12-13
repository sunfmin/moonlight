///|
/// The statement a nonce answer asks the passkey to sign, and the body a
/// browser posts back with `passkey`'s assertion over it.
async fn signed_body(passkey : Passkey, issued : @core.Answer) -> Json {
  guard issued is Receipt(body~) else { fail("no nonce") }
  guard (@json.parse(body) catch { _ => Json::null() }) is Object(o) &&
    o.get("nonce") is Some(String(nonce)) &&
    o.get("statement") is Some(String(statement)) else {
    fail("no nonce")
  }
  guard passkey.sign(statement) is Object(signed) else { fail("not signed") }
  signed["nonce"] = Json::string(nonce)
  Json::object(signed)
}

///|
async test "only the owner's passkey signs in for live control, once per nonce" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    let agent = Passkey::new(dir, "agent")
    let sign_ins = SignIns::new()
    // No nonce before the owner is enrolled.
    assert_true(sign_ins.issue(db) is Refused(..))
    ignore(enrolled(db, owner.enrollment(db)))
    // An agent's passkey signing a nonce of its own is refused.
    let foreign = signed_body(agent, sign_ins.issue(db))
    assert_true(sign_ins.redeem(db, foreign) is Err(_))
    // The owner's signature yields a sign-in, whose cookie is the owner's.
    let body = signed_body(owner, sign_ins.issue(db))
    guard sign_ins.redeem(db, body) is Ok(cookie) else {
      fail("the owner did not sign in")
    }
    assert_eq(sign_ins.role(Some(cookie)), Owner)
    // The same nonce, signed or not, is good once.
    assert_true(sign_ins.redeem(db, body) is Err(_))
    // A nonce never issued is refused, even signed by the owner.
    guard body is Object(forged) else { panic() }
    forged["nonce"] = Json::string("n1")
    assert_true(sign_ins.redeem(db, Json::object(forged)) is Err(_))
    // The agent's refused nonce was spent: signing it again as the owner
    // fails.
    guard foreign is Object(spent) && spent.get("nonce") is Some(String(n)) else {
      panic()
    }
    let statement = sign_in_statement(n)
    guard owner.sign(statement) is Object(again) else { panic() }
    again["nonce"] = Json::string(n)
    assert_true(sign_ins.redeem(db, Json::object(again)) is Err(_))
  })
}

///|
async test "a session token without the owner's cookie cannot act in the owner's session" {
  with_dir((dir, db) => {
    let owner = Passkey::new(dir, "owner")
    ignore(enrolled(db, owner.enrollment(db)))
    let sign_ins = SignIns::new()
    guard sign_ins.redeem(db, signed_body(owner, sign_ins.issue(db)))
      is Ok(cookie) else {
      fail("the owner did not sign in")
    }
    // The token is checked before; here only the cookie decides.
    assert_false(sign_ins.admits(Owner, None))
    assert_false(sign_ins.admits(Owner, Some("forged")))
    assert_true(sign_ins.admits(Owner, Some(cookie)))
    // An agent's session needs no cookie, and no cookie makes an owner.
    assert_true(sign_ins.admits(Agent, None))
    assert_eq(sign_ins.role(None), Agent)
    assert_eq(sign_ins.role(Some("forged")), Agent)
  })
}
