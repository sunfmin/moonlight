///|
/// The store's migration steps, in order: step `n` takes it from
/// `user_version` `n - 1` to `n`, each in a transaction of its own, run as
/// the store is opened (`tide-cli help database`). Only ever appended: a
/// released step is never edited, since stores past it never run it again.
/// The runtime keeps its own tables, `changes` and `store_config`, beside
/// these.
pub let migrations : Array[String] = [
  (
    #|CREATE TABLE images (digest TEXT PRIMARY KEY, png BLOB NOT NULL);
    #|CREATE TABLE submissions (id INTEGER PRIMARY KEY, project TEXT NOT NULL,
    #|  submitted TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TABLE versions (id INTEGER PRIMARY KEY, submission INTEGER NOT NULL REFERENCES submissions,
    #|  screen TEXT NOT NULL, revision INTEGER NOT NULL, digest TEXT NOT NULL REFERENCES images,
    #|  UNIQUE(submission,screen));
    #|CREATE VIEW history AS SELECT v.*, s.project, s.submitted FROM versions v
    #|  JOIN submissions s ON v.submission=s.id;
  ),
  (
    #|ALTER TABLE versions ADD COLUMN favourite INTEGER NOT NULL DEFAULT 0;
    #|ALTER TABLE versions ADD COLUMN approved INTEGER NOT NULL DEFAULT 0;
    #|CREATE TABLE annotations (id INTEGER PRIMARY KEY, version INTEGER NOT NULL REFERENCES versions,
    #|  x REAL NOT NULL CHECK (x BETWEEN 0 AND 1), y REAL NOT NULL CHECK (y BETWEEN 0 AND 1),
    #|  body TEXT NOT NULL, response TEXT NOT NULL DEFAULT '', token TEXT UNIQUE NOT NULL);
  ),
  (
    #|CREATE TABLE identity (uuid TEXT PRIMARY KEY);
    #|INSERT INTO identity VALUES(lower(hex(randomblob(16))));
    #|CREATE TABLE bindings(project TEXT PRIMARY KEY, checkout TEXT NOT NULL);
    #|ALTER TABLE annotations ADD COLUMN saved TEXT NOT NULL DEFAULT '';
    #|UPDATE annotations SET saved=coalesce((SELECT at FROM changes WHERE kind='annotation'
    #|  AND id=cast(annotations.id AS TEXT) LIMIT 1),'');
    #|CREATE TABLE deliveries(
    #|  annotation INTEGER PRIMARY KEY REFERENCES annotations, checkout TEXT NOT NULL,
    #|  attempt INTEGER NOT NULL DEFAULT 1, target INTEGER NOT NULL DEFAULT 0,
    #|  issue INTEGER NOT NULL DEFAULT 0, action TEXT NOT NULL DEFAULT '',
    #|  failure TEXT NOT NULL DEFAULT '', progress TEXT NOT NULL DEFAULT '',
    #|  worker TEXT NOT NULL DEFAULT '');
    #|CREATE TABLE events(annotation INTEGER NOT NULL, state TEXT NOT NULL, detail TEXT NOT NULL,
    #|  at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TRIGGER outcome AFTER UPDATE OF response ON annotations BEGIN
    #|  INSERT INTO events(annotation,state,detail) VALUES(new.id,'handled',new.response);
    #|END;
  ),
  (
    #|ALTER TABLE deliveries ADD COLUMN origin TEXT NOT NULL DEFAULT '';
    #|CREATE TABLE sources(project TEXT PRIMARY KEY, root TEXT NOT NULL DEFAULT '',
    #|  origin TEXT NOT NULL DEFAULT '', reason TEXT NOT NULL DEFAULT '',
    #|  mode TEXT NOT NULL DEFAULT 'auto');
    #|INSERT INTO sources(project,mode) SELECT project,'manual' FROM bindings;
    #|INSERT OR IGNORE INTO sources(project,mode,reason)
    #|  SELECT id,'off','已关闭自动投递，请用 moonlight bind 恢复' FROM changes
    #|  WHERE kind='binding' AND "to" IS NULL;
    #|INSERT OR IGNORE INTO sources(project,mode) SELECT DISTINCT project,'legacy' FROM submissions;
  ),
  // A version's subject is its screen in one scenario and variant; the
  // old `approved` flag stays as history, never a verdict.
  (
    #|ALTER TABLE versions ADD COLUMN scenario TEXT NOT NULL DEFAULT '';
    #|ALTER TABLE versions ADD COLUMN variant TEXT NOT NULL DEFAULT '';
    #|ALTER TABLE versions ADD COLUMN source TEXT NOT NULL DEFAULT '';
    #|ALTER TABLE versions ADD COLUMN provenance TEXT NOT NULL DEFAULT '';
    #|CREATE TABLE owners(credential TEXT PRIMARY KEY, key BLOB NOT NULL,
    #|  enrolled TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TABLE verdicts(id INTEGER PRIMARY KEY, subject TEXT NOT NULL,
    #|  statement TEXT NOT NULL, credential TEXT NOT NULL REFERENCES owners,
    #|  authenticator BLOB NOT NULL, client BLOB NOT NULL, signature BLOB NOT NULL,
    #|  at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TABLE requests(id INTEGER PRIMARY KEY, subject TEXT NOT NULL,
    #|  note TEXT NOT NULL DEFAULT '',
    #|  at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
  ),
  // A version's target and whether its observation stands for it (ADR
  // 0007): every version kept before has unknown provenance.
  (
    #|ALTER TABLE versions ADD COLUMN target TEXT NOT NULL DEFAULT '';
    #|ALTER TABLE versions ADD COLUMN eligibility TEXT NOT NULL DEFAULT 'unknown-provenance';
  ),
  // An annotation marks a point, or a box from that point: its width and
  // height in fractions of the version, both 0 for a point (ADR 0009).
  (
    #|ALTER TABLE annotations ADD COLUMN width REAL NOT NULL DEFAULT 0 CHECK (width BETWEEN 0 AND 1);
    #|ALTER TABLE annotations ADD COLUMN height REAL NOT NULL DEFAULT 0 CHECK (height BETWEEN 0 AND 1);
  ),
  // A discussion is pinned to a selection, its marks as JSON, on a live
  // capture, and agents append its entries; it is never delivered (ADR
  // 0010). A change carries its commit.
  (
    #|CREATE TABLE discussions(id INTEGER PRIMARY KEY, version INTEGER NOT NULL REFERENCES versions,
    #|  marks TEXT NOT NULL, at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TABLE entries(id INTEGER PRIMARY KEY, discussion INTEGER NOT NULL REFERENCES discussions,
    #|  kind TEXT NOT NULL CHECK (kind IN ('summary','proposal','decision','change','feedback')),
    #|  text TEXT NOT NULL, agent TEXT NOT NULL, session TEXT NOT NULL DEFAULT '',
    #|  proposal INTEGER NOT NULL DEFAULT 0, "commit" TEXT NOT NULL DEFAULT '',
    #|  after INTEGER NOT NULL DEFAULT 0, annotation INTEGER NOT NULL DEFAULT 0,
    #|  at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
    #|  CHECK (kind<>'change' OR "commit"<>''));
  ),
  // Images are files beside the store, not rows (ADR 0011). A store that
  // still keeps some is refused by the constraint named for the refusal,
  // `store_has_images`, and left as it was: never converted. With foreign
  // keys off, as the store keeps them, `versions.digest` names no table.
  (
    #|CREATE TEMP TABLE kept(images INTEGER CONSTRAINT store_has_images CHECK (images = 0));
    #|INSERT INTO kept SELECT count(*) FROM images;
    #|DROP TABLE kept;
    #|DROP TABLE images;
  ),
  // An agent withdraws a request, or retires a subject the app no longer
  // draws, each with why: the subject's versions up to `through` leave the
  // wall, as history. Neither touches a verdict.
  (
    #|CREATE TABLE withdrawals(request INTEGER PRIMARY KEY REFERENCES requests,
    #|  reason TEXT NOT NULL, at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|CREATE TABLE retirements(id INTEGER PRIMARY KEY, subject TEXT NOT NULL,
    #|  through INTEGER NOT NULL, reason TEXT NOT NULL,
    #|  at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
  ),
  // The owner decides each subject alone, and one passkey press signs the
  // decisions pending (ADR 0005): a pending decision is its statement, one
  // per subject, never a verdict. A verdict signed in a group keeps the
  // group statement its assertion signed, `signed`, '' for one that signed
  // its own statement.
  (
    #|CREATE TABLE pending(id INTEGER PRIMARY KEY, subject TEXT NOT NULL UNIQUE,
    #|  statement TEXT NOT NULL, at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')));
    #|ALTER TABLE verdicts ADD COLUMN signed TEXT NOT NULL DEFAULT '';
  ),
  // Keep annotations, discussion links, reply history and Git roots for flows.
  (
    #|DROP TABLE deliveries;
    #|DROP TABLE bindings;
    #|DELETE FROM events WHERE state <> 'handled';
    #|ALTER TABLE sources DROP COLUMN reason;
    #|UPDATE sources SET mode='auto' WHERE mode<>'ambiguous';
  ),
]
