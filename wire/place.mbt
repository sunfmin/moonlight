///|
/// One place of 现场: the app by its id, the target by its key
/// (`ios/iphone`), the scenario by its id, and the variant as
/// `@review.variant_key` names it; each "" where nothing is said of it. The
/// command that prints a link and the page that opens one both read it here
/// (ADR 0019).
#derive(Eq, Debug)
pub(all) struct Place {
  app : String
  target : String
  scenario : String
  variant : String
}

///|
/// No place: 现场 as it opens.
pub let no_place : Place = { app: "", target: "", scenario: "", variant: "", }

///|
/// The fragment of the page's address that names the place.
pub fn Place::fragment(self : Place) -> String {
  let named = [
    ("app", self.app),
    ("target", self.target),
    ("scenario", self.scenario),
    ("variant", self.variant),
  ]
  named.fold(init="#page=live", (hash, part) => {
    if part.1 == "" {
      hash
    } else {
      "\{hash}&\{part.0}=\{@percent.encode(part.1)}"
    }
  })
}

///|
/// Whether `finer` is this place, or one in it: all this one says, it says.
pub fn Place::holds(self : Place, finer : Place) -> Bool {
  let same = (said : String, other : String) => said == "" || said == other
  same(self.app, finer.app) &&
  same(self.target, finer.target) &&
  same(self.scenario, finer.scenario) &&
  same(self.variant, finer.variant)
}

///|
/// Whether the app's id outlives its provider: one that names neither its
/// app nor its package is known by its url, whose port the next start
/// changes.
pub fn lasting(app : String) -> Bool {
  !app.has_prefix("http://127.0.0.1:")
}
