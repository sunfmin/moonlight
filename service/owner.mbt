///|
/// The relying party an owner's passkey is bound to. The owner opens
/// Moonlight at `http://localhost:<port>`, a secure context on this host or
/// through a Rex forward, so the key never leaves the owner's device.
let rp_id : String = "localhost"

///|
/// A DER SubjectPublicKeyInfo of a P-256 key starts with these bytes; the
/// 65 that follow are the uncompressed point.
let p256_prefix : Bytes = b"\x30\x59\x30\x13\x06\x07\x2a\x86\x48\xce\x3d\x02\x01\x06\x08\x2a\x86\x48\xce\x3d\x03\x01\x07\x03\x42\x00"

///|
/// Why a ceremony or a verdict was refused: shown to the owner, never a path.
priv suberror Declined {
  Declined(String)
}

///|
fn hex(bytes : FixedArray[Byte]) -> String {
  bytes.iter().map(b => b.to_hex()).join("")
}

///|
/// The challenge a ceremony signs: the statement's SHA-256, base64url.
pub fn challenge(statement : String) -> String {
  let digest = @crypto.sha256(@utf8.encode(statement))
  @base64.encode(
    Bytes::from_array(digest.iter().collect()),
    padding=false,
    url_safe=true,
  )
}

///|
/// Base64 in either alphabet, padded or not, as WebAuthn and JSON carry it.
fn decode(text : String) -> Bytes raise Declined {
  let url = text
    .trim_end(chars="=")
    .to_owned()
    .replace_all(old="+", new="-")
    .replace_all(old="/", new="_")
  @base64.decode(padded(url), url_safe=true) catch {
    _ => raise Declined("编码无效")
  }
}

///|
fn padded(text : String) -> String {
  text + "=".repeat((4 - text.length() % 4) % 4)
}

///|
/// Checks a WebAuthn ceremony's client and authenticator data: its `type`,
/// that it signs `statement`, an origin on localhost, the relying party and
/// user presence and verification. The signature is `signed`'s.
fn ceremony(
  kind : String,
  statement : String,
  client : Bytes,
  authenticator : Bytes,
) -> Unit raise Declined {
  let data = @json.parse(@utf8.decode(client)) catch {
    _ => raise Declined("客户端数据无效")
  }
  guard data is Object(o) &&
    o.get("type") is Some(String(t)) &&
    o.get("challenge") is Some(String(c)) &&
    o.get("origin") is Some(String(origin)) else {
    raise Declined("客户端数据无效")
  }
  guard t == kind && c.trim_end(chars="=") == challenge(statement) else {
    raise Declined("签名与认可内容不符")
  }
  guard origin.strip_prefix("http://localhost:") is Some(port) &&
    port.length() > 0 &&
    port.iter().all(ch => ch >= '0' && ch <= '9') &&
    o.get("crossOrigin") is (None | Some(False)) else {
    raise Declined("请在 http://localhost 打开 Moonlight")
  }
  let rp = Bytes::from_iter(@crypto.sha256(@utf8.encode(rp_id)).iter())
  guard authenticator.length() >= 37 &&
    authenticator[0:32] == rp[:] &&
    (authenticator[32].to_int() & 0x05) == 0x05 else {
    raise Declined("需要主人在本人设备上验证")
  }
}

///|
/// Whether `signature` is the key's ECDSA P-256 signature of a WebAuthn
/// assertion, by the system's `/usr/bin/openssl`, which every macOS has.
async fn signed(
  key : Bytes,
  authenticator : Bytes,
  client : Bytes,
  signature : Bytes,
) -> Bool noraise {
  guard key.length() == 91 && key[0:26] == p256_prefix[:] else { return false }
  let dir = @fs.tmpdir(prefix="moonlight-verdict-") catch { _ => return false }
  defer (@fs.remove(dir, recursive=true) catch { _ => () })
  let pem = "-----BEGIN PUBLIC KEY-----\n\{@base64.encode(key)}\n-----END PUBLIC KEY-----\n"
  let message = Bytes::from_array(
    [..authenticator.to_array(), ..@crypto.sha256(client).iter().collect()],
  )
  try {
    @fs.write_text(dir + "/key.pem", pem)
    @fs.write_binary(dir + "/signature", signature)
    @fs.write_binary(dir + "/message", message)
    let result = @process.run(
      "/usr/bin/openssl",
      [
        "dgst",
        "-sha256",
        "-verify",
        dir + "/key.pem",
        "-signature",
        dir + "/signature",
        dir + "/message",
      ],
      inherit_env=false,
      stdin=Empty,
      stdout=Collect,
      stderr=Discard,
      accepted_exit_code=_ => true,
    )
    result.exit_code == 0 && result.stdout_text().contains("Verified OK")
  } catch {
    _ => false
  }
}

///|
/// An owner's WebAuthn assertion over a statement, as the browser sends it
/// or the store keeps it.
priv struct Assertion {
  credential : String
  authenticator : Bytes
  client : Bytes
  signature : Bytes
}

///|
/// The assertion `json` carries: its credential and base64 parts.
fn Assertion::from_json(json : Json) -> Assertion raise Declined {
  guard json is Object(o) &&
    o.get("credential") is Some(String(credential)) &&
    o.get("authenticator") is Some(String(authenticator)) &&
    o.get("client") is Some(String(client)) &&
    o.get("signature") is Some(String(signature)) else {
    raise Declined("认可内容无效")
  }
  {
    credential,
    authenticator: decode(authenticator),
    client: decode(client),
    signature: decode(signature),
  }
}

///|
/// Refuses the assertion unless its ceremony is over `statement` and `key`
/// signed it, saying which failed.
async fn Assertion::check(
  self : Assertion,
  key : Bytes,
  statement : String,
) -> Unit raise Declined {
  ceremony("webauthn.get", statement, self.client, self.authenticator)
  guard signed(key, self.authenticator, self.client, self.signature) else {
    raise Declined("签名无效")
  }
}

///|
/// Whether the assertion is `key`'s, over `statement`.
async fn Assertion::verifies(
  self : Assertion,
  key : Bytes,
  statement : String,
) -> Bool {
  self.check(key, statement) catch {
    _ => return false
  }
  true
}

///|
/// What enrolling the owner signs: this store, by its identity.
fn enrollment(store : String) -> String {
  let json : Json = { "moonlight": "owner/1", "store": store }
  json.stringify()
}

///|
/// The fingerprint a consumer pins: the SHA-256 of the owner's public key.
fn fingerprint(key : Bytes) -> String {
  hex(@crypto.sha256(key))
}

///|
/// The owner, as the browser and `verdicts` show it: `null` before one is
/// enrolled, else the credential to ask for, its key's fingerprint, the key
/// itself as base64 DER SubjectPublicKeyInfo for a consumer to pin, and when.
fn owner(tx : @db.Tx) -> Json raise {
  match
    tx.query("SELECT credential,key,enrolled FROM owners ORDER BY rowid", []) {
    [] => Json::null()
    [row, ..] =>
      {
        "credential": row.text(0),
        "key": fingerprint(row.blob(1)),
        "public_key": @base64.encode(row.blob(1)),
        "enrolled": row.text(2),
      }
  }
}

///|
/// What the browser signs to enroll the owner, and who is enrolled.
pub async fn owner_state(db : String) -> Json raise @db.StoreError {
  let store = @db.open(db, migrations=@core.migrations)
  defer store.close()
  store.read(tx => {
    let statement = enrollment(identity(tx))
    {
      "owner": owner(tx),
      "statement": statement,
      "challenge": challenge(statement),
      "rp": rp_id,
    }
  })
}

///|
/// Enrolls the store's one owner from a WebAuthn registration: the
/// credential, its public key as DER SubjectPublicKeyInfo, and the client and
/// authenticator data, each base64. Only the first enrollment is accepted:
/// a second key cannot replace the owner's (ADR 0005).
pub async fn enroll(db : String, json : Json) -> @core.Answer {
  guard json is Object(o) &&
    o.get("credential") is Some(String(credential)) &&
    credential != "" &&
    o.get("key") is Some(String(key)) &&
    o.get("client") is Some(String(client)) &&
    o.get("authenticator") is Some(String(authenticator)) else {
    return @core.Answer::usage("invalid enrollment")
  }
  with_store(db, store => {
    let refusal = store.write(dry_run=false, tx => {
        if !tx.query("SELECT 1 FROM owners", []).is_empty() {
          return "主人已登记"
        }
        try {
          let key = decode(key)
          guard key.length() == 91 && key[0:26] == p256_prefix[:] else {
            raise Declined("只接受 P-256 通行密钥")
          }
          ceremony(
            "webauthn.create",
            enrollment(identity(tx)),
            decode(client),
            decode(authenticator),
          )
          tx.execute("INSERT INTO owners(credential,key) VALUES(?,?)", [
            Text(credential),
            Blob(key),
          ])
          tx.change(
            kind="owner",
            id=credential,
            from=None,
            to=Some({ "key": fingerprint(key) }),
          )
          ""
        } catch {
          Declined(why) => why
          e => raise e
        }
      }).0
    if refusal == "" {
      receipt(true)
    } else {
      @core.Answer::usage(refusal)
    }
  })
}

///|
/// What the owner signs to sign in for live control: a one-time `nonce`
/// the server issued.
pub fn sign_in_statement(nonce : String) -> String {
  let json : Json = { "moonlight": "sign-in/1", "nonce": nonce }
  json.stringify()
}

///|
/// Whether `json` is the enrolled owner's assertion over `statement`: the
/// same ceremony and signature a verdict needs, for a statement the caller
/// issued and checks itself.
pub async fn attests(db : String, statement : String, json : Json) -> Bool {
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
