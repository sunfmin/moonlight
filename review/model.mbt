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
  favourite : Bool
  approved : Bool
  annotations : Array[Annotation]
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Annotation {
  id : Int32
  x : Double
  y : Double
  text : String
  response : String
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) enum Edit {
  Favourite(Int32, Bool)
  Approve(Int32, Bool)
  Pin(Int32, Double, Double, String, String)
}
