///|
/// Minimal typed DSL scaffold for the JS/TS Typed lane.
/// This keeps type parameters at the API boundary while reusing the core AST.

///|
pub struct Query[I, O] {
  filter : @core.Filter
  _input : I?
  _output : O?
}

///|
fn[I, O] query_of_filter(filter : @core.Filter) -> Query[I, O] {
  { filter, _input: None, _output: None, }
}

///|
pub fn[I, O] Query::to_filter(query : Query[I, O]) -> @core.Filter {
  query.filter
}

///|
#export_name("identity")
pub fn identity() -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::identity())
}

///|
#export_name("field")
pub fn field(name : String) -> Query[@core.Value, @core.Value] {
  query_of_filter(
    @core.Filter::pipe(@core.Filter::identity(), @core.Filter::field(name)),
  )
}

///|
#export_name("index")
pub fn index(i : Int32) -> Query[@core.Value, @core.Value] {
  query_of_filter(
    @core.Filter::pipe(@core.Filter::identity(), @core.Filter::index(i)),
  )
}

///|
#export_name("pipe")
pub fn pipe(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::pipe(left.filter, right.filter))
}

///|
#export_name("map")
pub fn map(
  inner : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::call("map", [inner.filter]))
}

///|
/// Additional typed-lane combinators (still Value -> Value focused).
/// These keep typed DSL authoring practical without exposing raw AST builders.

///|
#export_name("literal")
pub fn literal(value : @core.Value) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::literal(value))
}

///|
#export_name("iter")
pub fn iter() -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::iter())
}

///|
#export_name("comma")
pub fn comma(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::comma(left.filter, right.filter))
}

///|
#export_name("call")
pub fn call(
  name : String,
  args : FixedArray[Query[@core.Value, @core.Value]],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(
    @core.Filter::call(name, args.iter().map(q => q.filter).to_array()),
  )
}

///|
#export_name("select")
pub fn select(
  pred : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  call("select", [pred])
}

///|
#export_name("eq")
pub fn eq(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::eq(left.filter, right.filter))
}

///|
#export_name("lt")
pub fn lt(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::lt(left.filter, right.filter))
}

///|
#export_name("gt")
pub fn gt(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::gt(left.filter, right.filter))
}

///|
#export_name("and_")
pub fn and_(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::and_(left.filter, right.filter))
}

///|
#export_name("or_")
pub fn or_(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::or_(left.filter, right.filter))
}

///|
#export_name("not_")
pub fn not_(
  value : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::not(value.filter))
}

///|
#export_name("add")
pub fn add(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::add(left.filter, right.filter))
}

///|
#export_name("if_else")
pub fn if_else(
  cond : Query[@core.Value, @core.Value],
  then_ : Query[@core.Value, @core.Value],
  else_ : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(
    @core.Filter::if_else(cond.filter, then_.filter, else_.filter),
  )
}

///|
#export_name("fallback")
pub fn fallback(
  left : Query[@core.Value, @core.Value],
  right : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::fallback(left.filter, right.filter))
}

///|
#export_name("try_catch")
pub fn try_catch(
  inner : Query[@core.Value, @core.Value],
  handler : Query[@core.Value, @core.Value],
) -> Query[@core.Value, @core.Value] {
  query_of_filter(@core.Filter::try_catch(inner.filter, handler.filter))
}

///|
#export_name("query")
pub fn query(
  query : Query[@core.Value, @core.Value],
  input : @core.Value,
) -> Result[FixedArray[@core.Value], String] {
  let compiled = @core.CompiledFilter::from_filter(query.filter)
  Ok(FixedArray::from_iter(@core.execute(compiled, input).iter())) catch {
    err => Err(err.to_string())
  }
}

///|
#export_name("query_json_text")
pub fn query_json_text(
  query : Query[@core.Value, @core.Value],
  input : String,
) -> Result[FixedArray[String], String] {
  let compiled = @core.CompiledFilter::from_filter(query.filter)
  Ok(
    FixedArray::from_iter(@core.run_compiled_json_text(compiled, input).iter()),
  ) catch {
    err => Err(err.to_string())
  }
}
