///|
/// The owner's sign-ins of one `moonlight serve` (ADR 0006): the nonces
/// handed out, each good once, and the cookies of browsers whose passkey
/// signed one. Nothing is stored; a restart signs everyone out.
pub struct SignIns {
  priv nonces : Map[String, Bool]
  priv cookies : Map[String, Bool]
}

///|
pub fn SignIns::new() -> SignIns {
  { nonces: Map([]), cookies: Map([]), }
}

///|
/// What the owner signs to sign in: a one-time `nonce` this server issued.
fn sign_in_statement(nonce : String) -> String {
  let json : Json = { "moonlight": "sign-in/1", "nonce": nonce }
  json.stringify()
}

///|
/// A new nonce, good once, and what the enrolled passkey signs over it: the
/// statement, its challenge and the credential to ask for. `None` before an
/// owner is enrolled.
pub async fn SignIns::issue(self : SignIns, db : String) -> Json? {
  let credential = try {
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    store.read(tx => owner(tx))
  } catch {
    _ => return None
  }
  guard credential is Object(o) && o.get("credential") is Some(credential) else {
    return None
  }
  let nonce = @live.token()
  self.nonces[nonce] = true
  let statement = sign_in_statement(nonce)
  Some({
    "nonce": nonce,
    "statement": statement,
    "challenge": challenge(statement),
    "credential": credential,
  })
}

///|
/// Redeems the nonce `json` names, once, whatever the outcome: the cookie of
/// a new sign-in when `json` is the enrolled passkey's assertion over it,
/// else `None`.
pub async fn SignIns::redeem(
  self : SignIns,
  db : String,
  json : Json,
) -> String? {
  guard json is Object(o) &&
    o.get("nonce") is Some(String(nonce)) &&
    self.nonces.contains(nonce) else {
    return None
  }
  self.nonces.remove(nonce)
  guard attests(db, sign_in_statement(nonce), json) else { return None }
  let cookie = @live.token()
  self.cookies[cookie] = true
  Some(cookie)
}

///|
/// Who a browser holding `cookie` is: the owner only for a cookie a sign-in
/// handed out.
pub fn SignIns::role(self : SignIns, cookie : String?) -> @live.Role {
  match cookie {
    Some(cookie) if self.cookies.contains(cookie) => Owner
    _ => Agent
  }
}

///|
/// Whether a caller holding `cookie` may act in a session of `role`, its
/// token already checked: the owner's session also needs the owner's cookie.
pub fn SignIns::admits(
  self : SignIns,
  role : @live.Role,
  cookie : String?,
) -> Bool {
  role == Agent || self.role(cookie) == Owner
}

///|
/// Whether `json` is the enrolled owner's assertion over `statement`: the
/// same ceremony and signature a verdict needs.
async fn attests(db : String, statement : String, json : Json) -> Bool {
  try {
    let assertion = Assertion::from_json(json)
    let store = @db.open(db, migrations=@core.migrations)
    defer store.close()
    let keys = store.read(tx => {
      tx
      .query("SELECT key FROM owners WHERE credential=?", [
        Text(assertion.credential),
      ])
      .map(row => row.blob(0))
    })
    keys is [key] && assertion.verifies(key, statement)
  } catch {
    _ => false
  }
}
