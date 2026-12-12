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
  saved : String
  status : String
  checkout : String
  attempt : Int32
  issue : Int32
  action : String
  failure : String
  progress : String
  worker : String
  events : Array[Event]
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Event {
  state : String
  detail : String
  at : String
}

///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) enum Edit {
  Send(Int32, Int32)
  Favourite(Int32, Bool)
  Approve(Int32, Bool)
  Pin(Int32, Double, Double, String, String)
}

///|
pub let review_title : String = "处理画面反馈"
