///|
#export_name("chengqi_dispatch")
pub fn chengqi_dispatch(request : String) -> String {
  @core.dispatch_json(request)
}
