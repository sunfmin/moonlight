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
/// A new nonce, good once, and what the enrolled passkey signs over it: the
/// statement, its challenge and the credential to ask for; a refusal before
/// an owner is enrolled.
pub async fn SignIns::issue(self : SignIns, db : String) -> @core.Answer {
  let nonce = @live.token()
  let answer = handle(SignInChallenge(nonce~), db~)
  if answer is Receipt(..) {
    self.nonces[nonce] = true
  }
  answer
}

///|
/// Redeems the nonce `json` names, once, whatever the outcome: the cookie of
/// a new sign-in when `json` is the enrolled passkey's assertion over it,
/// else the refusal saying why.
pub async fn SignIns::redeem(
  self : SignIns,
  db : String,
  json : Json,
) -> Result[String, @core.Answer] {
  guard json is Object(o) &&
    o.get("nonce") is Some(String(nonce)) &&
    self.nonces.contains(nonce) else {
    return Err(@core.Answer::usage("登录已失效，请重新登录"))
  }
  self.nonces.remove(nonce)
  let answer = handle(SignIn(nonce~, assertion=json.stringify()), db~)
  guard answer is Receipt(..) else { return Err(answer) }
  let cookie = @live.token()
  self.cookies[cookie] = true
  Ok(cookie)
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
/// What the owner signs to sign in: a one-time `nonce` the server issued.
fn sign_in_statement(nonce : String) -> String {
  let json : Json = { "moonlight": "sign-in/1", "nonce": nonce }
  json.stringify()
}

///|
/// What the owner signs to sign in with `nonce`, one the server issued.
fn sign_in_challenge(store : @db.Store, nonce : String) -> @core.Answer raise {
  reading(store, tx => {
    to_sign(tx, sign_in_statement(nonce), { "nonce": Json::string(nonce) })
  })
}

///|
/// Signs the owner in when `json` is the enrolled owner's assertion over the
/// sign-in statement of `nonce`: the same ceremony and signature a verdict
/// needs. Only `SignIns::redeem` holds the nonces it may be.
async fn sign_in(
  store : @db.Store,
  nonce : String,
  json : Json,
) -> @core.Answer {
  let assertion = Assertion::from_json(json)
  assertion.check(owner_key(store, assertion), sign_in_statement(nonce))
  receipt(true)
}
