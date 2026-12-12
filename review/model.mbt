///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Version {
  id : Int32
  project : String
  screen : String
  digest : String
  revision : Int32
  submission : Int32
  submitted : String
}
