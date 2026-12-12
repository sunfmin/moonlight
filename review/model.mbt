///|
#derive(Eq, ToJson, @json.FromJson)
pub(all) struct Version {
  id : Int32
  project : String
  checkout : String
  reason : String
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

///|
pub let review_description : String = "查看每条标注所在版本的原图和位置，对照当前画面核实问题。按需调整并验证，逐条回复处理结果。"
