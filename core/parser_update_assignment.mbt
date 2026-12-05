///|
fn update_path_segment(filter : Filter) -> Value? {
  match filter {
    Field(name) => Some(Value::string(name))
    Index(i) => Some(Value::number(i.to_double()))
    _ => None
  }
}

///|
fn update_path_from_filter(filter : Filter) -> Array[Value]? {
  match filter {
    Identity => Some([])
    Pipe(left, right) =>
      match update_path_from_filter(left) {
        Some(segments) =>
          match update_path_segment(right) {
            Some(segment) => {
              let out = segments.copy()
              out.push(segment)
              Some(out)
            }
            None => None
          }
        None => None
      }
    _ => None
  }
}

///|
fn update_static_slice_target(
  filter : Filter,
) -> (Array[Value], Int32?, Int32?)? {
  match filter {
    Pipe(base, Slice(start, end)) =>
      match update_path_from_filter(base) {
        Some(path) => Some((path, start, end))
        None => None
      }
    _ => None
  }
}

///|
fn update_slice_bound_filter(index : Int32?) -> Filter {
  match index {
    Some(v) => Filter::literal(Value::number(v.to_double()))
    None => Filter::literal(Value::null())
  }
}

///|
fn update_dynamic_slice_target(filter : Filter) -> (Filter, Filter, Filter)? {
  match filter {
    As(
      base,
      base_tmp,
      As(start_filter, start_tmp, As(end_filter, end_tmp, slice_access0)),
    ) => {
      let slice_access = match slice_access0 {
        Try(inner) => inner
        _ => slice_access0
      }
      match slice_access {
        Pipe(Var(bound_base), Call("_slice", args)) =>
          if args.length() != 2 {
            None
          } else {
            match (args[0], args[1]) {
              (Var(bound_start), Var(bound_end)) =>
                if bound_base == base_tmp &&
                  bound_start == start_tmp &&
                  bound_end == end_tmp {
                  Some((base, start_filter, end_filter))
                } else {
                  None
                }
              _ => None
            }
          }
        _ => None
      }
    }
    _ => None
  }
}

///|
fn update_strip_identity_pipe(filter : Filter) -> Filter {
  match filter {
    Pipe(Identity, inner) => inner
    _ => filter
  }
}

///|
fn update_merge_slice_base(prefix : Filter, suffix_base : Filter) -> Filter {
  match suffix_base {
    Identity => prefix
    _ => Filter::pipe(prefix, suffix_base)
  }
}

///|
fn update_slice_target(filter : Filter) -> (Filter, Filter, Filter)? {
  match filter {
    Pipe(base, Slice(start, end)) =>
      Some(
        (base, update_slice_bound_filter(start), update_slice_bound_filter(end)),
      )
    Pipe(prefix, right) => {
      let right0 = update_strip_identity_pipe(right)
      match right0 {
        Slice(start, end) =>
          Some(
            (
              prefix,
              update_slice_bound_filter(start),
              update_slice_bound_filter(end),
            ),
          )
        _ =>
          match update_dynamic_slice_target(right0) {
            Some((suffix_base, start_filter, end_filter)) =>
              Some(
                (
                  update_merge_slice_base(prefix, suffix_base),
                  start_filter,
                  end_filter,
                ),
              )
            None => update_dynamic_slice_target(filter)
          }
      }
    }
    _ => update_dynamic_slice_target(filter)
  }
}

///|
fn FilterCursor::lower_dynamic_slice_update_assignment(
  ctx : FilterCursor,
  base : Filter,
  start_arg : Filter,
  end_arg : Filter,
  op : UpdateAssignOp,
  right : Filter,
) -> Filter {
  let input_tmp = ctx.fresh_as_tmp()
  let path_tmp = ctx.fresh_as_tmp()
  let start_tmp = ctx.fresh_as_tmp()
  let end_tmp = ctx.fresh_as_tmp()
  let input_var = Filter::var_(input_tmp)
  let path_var = Filter::var_(path_tmp)
  let start_var = Filter::var_(start_tmp)
  let end_var = Filter::var_(end_tmp)
  let source = Filter::pipe(input_var, Filter::call("path", [base]))
  let init = input_var
  let current_base = Filter::call("getpath", [path_var])
  let current_slice = Filter::pipe(
    current_base,
    Filter::call("_slice", [start_var, end_var]),
  )

  let lowered = match op {
    Update => {
      let updated_slice = Filter::if_else(
        Filter::call("isempty", [Filter::pipe(current_slice, right)]),
        Filter::literal(Value::array([])),
        Filter::call("first", [Filter::pipe(current_slice, right)]),
      )
      let value_tmp = ctx.fresh_as_tmp()
      let value_var = Filter::var_(value_tmp)
      let updated_base = Filter::pipe(
        current_base,
        Filter::call("_set_slice", [start_var, end_var, value_var]),
      )
      let update_step = Filter::as_(
        updated_slice,
        value_tmp,
        Filter::call("setpath", [path_var, updated_base]),
      )
      Filter::reduce(source, path_tmp, init, update_step)
    }
    _ => {
      let value_tmp = ctx.fresh_as_tmp()
      let value_var = Filter::var_(value_tmp)
      let updated_slice = lower_update_assign_op(op, current_slice, value_var)
      let updated_tmp = ctx.fresh_as_tmp()
      let updated_var = Filter::var_(updated_tmp)
      let updated_base = Filter::pipe(
        current_base,
        Filter::call("_set_slice", [start_var, end_var, updated_var]),
      )
      let update_step = Filter::as_(
        updated_slice,
        updated_tmp,
        Filter::call("setpath", [path_var, updated_base]),
      )
      let right_values = Filter::pipe(input_var, right)
      Filter::as_(
        right_values,
        value_tmp,
        Filter::reduce(source, path_tmp, init, update_step),
      )
    }
  }

  Filter::as_(
    Filter::identity(),
    input_tmp,
    Filter::as_(start_arg, start_tmp, Filter::as_(end_arg, end_tmp, lowered)),
  )
}

///|
fn lower_update_assign_op(
  op : UpdateAssignOp,
  current : Filter,
  right : Filter,
) -> Filter {
  match op {
    Set => right
    Update => Filter::call("first", [Filter::pipe(current, right)])
    Add => Filter::add(current, right)
    Sub => Filter::sub(current, right)
    Mul => Filter::mul(current, right)
    Div => Filter::div(current, right)
    Mod => Filter::mod_(current, right)
    Fallback => Filter::fallback(current, right)
  }
}

///|
fn FilterCursor::lower_update_assignment(
  ctx : FilterCursor,
  left : Filter,
  op : UpdateAssignOp,
  right : Filter,
) -> Filter {
  match update_static_slice_target(left) {
    Some((base_path, start, end)) => {
      let input_tmp = ctx.fresh_as_tmp()
      let value_tmp = ctx.fresh_as_tmp()
      let input_var = Filter::var_(input_tmp)
      let value_var = Filter::var_(value_tmp)
      let start_arg = update_slice_bound_filter(start)
      let end_arg = update_slice_bound_filter(end)
      let base_for_getpath = Filter::literal(Value::array(base_path.copy()))
      let base_for_setpath = Filter::literal(Value::array(base_path))
      let base_value = if base_path.length() == 0 {
        input_var
      } else {
        Filter::call("getpath", [base_for_getpath])
      }
      let current_slice = Filter::pipe(
        base_value,
        Filter::call("_slice", [start_arg, end_arg]),
      )
      let updated_slice = match op {
        Update => {
          let rhs_values = Filter::pipe(current_slice, right)
          Filter::if_else(
            Filter::call("isempty", [rhs_values]),
            Filter::literal(Value::array([])),
            Filter::call("first", [Filter::pipe(current_slice, right)]),
          )
        }
        _ => lower_update_assign_op(op, current_slice, right)
      }
      let updated_base = Filter::pipe(
        base_value,
        Filter::call("_set_slice", [start_arg, end_arg, value_var]),
      )
      let updated_root = if base_path.length() == 0 {
        updated_base
      } else {
        Filter::pipe(
          input_var,
          Filter::call("setpath", [base_for_setpath, updated_base]),
        )
      }
      return Filter::as_(
        Filter::identity(),
        input_tmp,
        Filter::as_(updated_slice, value_tmp, updated_root),
      )
    }
    None => ()
  }

  match update_slice_target(left) {
    Some((base, start_arg, end_arg)) =>
      return ctx.lower_dynamic_slice_update_assignment(
        base, start_arg, end_arg, op, right,
      )
    None => ()
  }

  match update_path_from_filter(left) {
    Some(path) => {
      let current_value = Filter::call("getpath", [
        Filter::literal(Value::array(path.copy())),
      ])
      match op {
        Update => {
          let rhs_values = Filter::pipe(current_value, right)
          let is_empty = Filter::call("isempty", [rhs_values])
          let set_value = Filter::call("first", [
            Filter::pipe(current_value, right),
          ])
          let set_expr = Filter::call("setpath", [
            Filter::literal(Value::array(path.copy())),
            set_value,
          ])
          let del_expr = Filter::call("delpaths", [
            Filter::literal(Value::array([Value::array(path)])),
          ])
          Filter::if_else(is_empty, del_expr, set_expr)
        }
        _ => {
          let updated_value = lower_update_assign_op(op, current_value, right)
          Filter::call("setpath", [
            Filter::literal(Value::array(path)),
            updated_value,
          ])
        }
      }
    }
    None => {
      // Lower dynamic/complex update lhs via reduce(path(lhs)).
      let input_tmp = ctx.fresh_as_tmp()
      let path_tmp = ctx.fresh_as_tmp()
      let paths_tmp = ctx.fresh_as_tmp()
      let updated_tmp = ctx.fresh_as_tmp()
      let input_var = Filter::var_(input_tmp)
      let source = Filter::pipe(input_var, Filter::call("path", [left]))
      let init = input_var
      match op {
        Update => {
          let paths_var = Filter::var_(paths_tmp)
          let updated_var = Filter::var_(updated_tmp)
          let path_var = Filter::var_(path_tmp)
          let path_stream = Filter::pipe(paths_var, Filter::iter())
          let current_value = Filter::call("getpath", [path_var])
          let original_value = Filter::pipe(
            input_var,
            Filter::call("getpath", [path_var]),
          )
          let update_step = Filter::if_else(
            Filter::call("isempty", [Filter::pipe(current_value, right)]),
            Filter::identity(),
            Filter::call("setpath", [
              path_var,
              Filter::call("first", [Filter::pipe(current_value, right)]),
            ]),
          )
          let updated_root = Filter::reduce(
            path_stream, path_tmp, init, update_step,
          )
          let delete_step = Filter::if_else(
            Filter::call("isempty", [Filter::pipe(original_value, right)]),
            Filter::add(Filter::identity(), Array([path_var])),
            Filter::identity(),
          )
          let delete_paths = Filter::reduce(
            path_stream,
            path_tmp,
            Array([]),
            delete_step,
          )
          Filter::as_(
            Filter::identity(),
            input_tmp,
            Filter::as_(
              Array([source]),
              paths_tmp,
              Filter::as_(
                updated_root,
                updated_tmp,
                Filter::pipe(
                  updated_var,
                  Filter::call("delpaths", [delete_paths]),
                ),
              ),
            ),
          )
        }
        _ => {
          let path_var = Filter::var_(path_tmp)
          let value_tmp = ctx.fresh_as_tmp()
          let value_var = Filter::var_(value_tmp)
          let current_value = Filter::call("getpath", [path_var])
          let right_values = Filter::pipe(input_var, right)
          let updated_value = lower_update_assign_op(
            op, current_value, value_var,
          )
          let update = Filter::call("setpath", [path_var, updated_value])
          Filter::as_(
            Filter::identity(),
            input_tmp,
            Filter::as_(
              right_values,
              value_tmp,
              Filter::reduce(source, path_tmp, init, update),
            ),
          )
        }
      }
    }
  }
}
