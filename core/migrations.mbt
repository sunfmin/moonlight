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
]
