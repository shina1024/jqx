///|
fn call_require_number(_name : String, value : Value) -> Double raise EvalError {
  match value {
    Number(n, _) => n
    _ => raise TypeError(json_type_with_value(value) + " number required")
  }
}

///|
fn execute_binary_math_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  apply : (Double, Double) -> Double,
) -> Array[Value] raise EvalError {
  if args.length() != 2 {
    raise UnknownFunction(name)
  }
  let firsts = execute_with_runtime(runtime, args[0], input, env)
  let seconds = execute_with_runtime(runtime, args[1], input, env)
  let out = []
  for second_value in seconds {
    for first_value in firsts {
      let a = call_require_number(name, first_value)
      let b = call_require_number(name, second_value)
      out.push(json_number_value(apply(a, b)))
    }
  }
  out
}

///|
fn execute_ternary_math_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
  apply : (Double, Double, Double) -> Double,
) -> Array[Value] raise EvalError {
  if args.length() != 3 {
    raise UnknownFunction(name)
  }
  let firsts = execute_with_runtime(runtime, args[0], input, env)
  let seconds = execute_with_runtime(runtime, args[1], input, env)
  let thirds = execute_with_runtime(runtime, args[2], input, env)
  let out = []
  for third_value in thirds {
    for second_value in seconds {
      for first_value in firsts {
        let a = call_require_number(name, first_value)
        let b = call_require_number(name, second_value)
        let c = call_require_number(name, third_value)
        out.push(json_number_value(apply(a, b, c)))
      }
    }
  }
  out
}

///|
fn append_range_outputs(
  out : Array[Value],
  start : Double,
  end : Double,
  step : Double,
) -> Unit raise EvalError {
  if step == 0.0 || step != step {
    raise TypeError("range() step cannot be zero")
  }
  let mut current = start
  if step > 0.0 {
    while current < end {
      out.push(json_number_value(current))
      current += step
    }
  } else {
    while current > end {
      out.push(json_number_value(current))
      current += step
    }
  }
}

///|
fn parse_decimal_digits(s : String, start : Int32, count : Int32) -> Int32? {
  if start < 0 || count < 0 || start + count > s.length() {
    return None
  }
  let mut value = 0
  for i in 0..<count {
    let code = s.unsafe_get(start + i).to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      return None
    }
    value = value * 10 + (code - '0'.to_int())
  }
  Some(value)
}

///|
fn is_leap_year(year : Int32) -> Bool {
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

///|
fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    1 => 31
    2 => if is_leap_year(year) { 29 } else { 28 }
    3 => 31
    4 => 30
    5 => 31
    6 => 30
    7 => 31
    8 => 31
    9 => 30
    10 => 31
    11 => 30
    12 => 31
    _ => 0
  }
}

///|
fn days_from_civil(year : Int32, month : Int32, day : Int32) -> Int32 {
  let adjusted_year = if month <= 2 { year - 1 } else { year }
  let era = if adjusted_year >= 0 {
    adjusted_year / 400
  } else {
    (adjusted_year - 399) / 400
  }
  let year_of_era = adjusted_year - era * 400
  let shifted_month = if month > 2 { month - 3 } else { month + 9 }
  let day_of_year = (153 * shifted_month + 2) / 5 + day - 1
  let day_of_era = year_of_era * 365 +
    year_of_era / 4 -
    year_of_era / 100 +
    day_of_year
  era * 146097 + day_of_era - 719468
}

///|
fn days_from_civil_i64(year : Int64, month : Int64, day : Int64) -> Int64 {
  let adjusted_year = if month <= 2L { year - 1L } else { year }
  let era = if adjusted_year >= 0L {
    adjusted_year / 400L
  } else {
    (adjusted_year - 399L) / 400L
  }
  let year_of_era = adjusted_year - era * 400L
  let shifted_month = if month > 2L { month - 3L } else { month + 9L }
  let day_of_year = (153L * shifted_month + 2L) / 5L + day - 1L
  let day_of_era = year_of_era * 365L +
    year_of_era / 4L -
    year_of_era / 100L +
    day_of_year
  era * 146097L + day_of_era - 719468L
}

///|
fn floor_div_i64(a : Int64, b : Int64) -> Int64 {
  let quotient = a / b
  let remainder = a % b
  if remainder < 0L {
    quotient - 1L
  } else {
    quotient
  }
}

///|
fn carry_time_field(
  fields : Array[Double],
  field_index : Int32,
  next_index : Int32,
  unit : Double,
  units_per_next : Double,
) -> Unit {
  let carry = (fields[field_index] / unit).trunc()
  fields[field_index] = fields[field_index] - carry * unit
  fields[next_index] = fields[next_index] + carry * units_per_next
}

///|
fn parse_rfc3339_utc_seconds(s : String) -> Double? {
  if s.length() != 20 {
    return None
  }
  guard s.unsafe_get(4).to_int().unsafe_to_char() == '-' else { return None }
  guard s.unsafe_get(7).to_int().unsafe_to_char() == '-' else { return None }
  guard s.unsafe_get(10).to_int().unsafe_to_char() == 'T' else { return None }
  guard s.unsafe_get(13).to_int().unsafe_to_char() == ':' else { return None }
  guard s.unsafe_get(16).to_int().unsafe_to_char() == ':' else { return None }
  guard s.unsafe_get(19).to_int().unsafe_to_char() == 'Z' else { return None }

  let year = match parse_decimal_digits(s, 0, 4) {
    Some(v) => v
    None => return None
  }
  let month = match parse_decimal_digits(s, 5, 2) {
    Some(v) => v
    None => return None
  }
  let day = match parse_decimal_digits(s, 8, 2) {
    Some(v) => v
    None => return None
  }
  let hour = match parse_decimal_digits(s, 11, 2) {
    Some(v) => v
    None => return None
  }
  let minute = match parse_decimal_digits(s, 14, 2) {
    Some(v) => v
    None => return None
  }
  let second = match parse_decimal_digits(s, 17, 2) {
    Some(v) => v
    None => return None
  }

  if month < 1 || month > 12 {
    return None
  }
  let max_day = days_in_month(year, month)
  if day < 1 || day > max_day {
    return None
  }
  if hour < 0 || hour > 23 {
    return None
  }
  if minute < 0 || minute > 59 {
    return None
  }
  if second < 0 || second > 59 {
    return None
  }

  let days = days_from_civil(year, month, day).to_double()
  let total = days * 86400.0 +
    hour.to_double() * 3600.0 +
    minute.to_double() * 60.0 +
    second.to_double()
  Some(total)
}

///|
fn parse_date_digits(
  s : String,
  start : Int32,
  max_digits : Int32,
) -> (Int32, Int32)? {
  let mut pos = start
  let mut value = 0
  while pos < s.length() && pos - start < max_digits {
    let code = s.unsafe_get(pos).to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      break
    }
    value = value * 10 + code - '0'.to_int()
    pos += 1
  }
  if pos == start {
    None
  } else {
    Some((value, pos))
  }
}

///|
fn parse_date_separator(s : String, pos : Int32, separator : Char) -> Int32? {
  if pos < s.length() && s.unsafe_get(pos).to_int() == separator.to_int() {
    Some(pos + 1)
  } else {
    None
  }
}

///|
// jq 1.8.2 defines fromdateiso8601 as strptime("%Y-%m-%dT%H:%M:%SZ") | mktime.
// Its strptime accepts one- or two-digit fields, calendar overflow up to day 31,
// leap seconds, and a trailing whitespace-delimited suffix ignored by mktime.
fn parse_jq_182_fromdate_seconds(s : String) -> Double? {
  let (year, pos) = match parse_date_digits(s, 0, 4) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, '-') {
    Some(next) => next
    None => return None
  }
  let (month, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, '-') {
    Some(next) => next
    None => return None
  }
  let (day, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, 'T') {
    Some(next) => next
    None => return None
  }
  let (hour, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, ':') {
    Some(next) => next
    None => return None
  }
  let (minute, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, ':') {
    Some(next) => next
    None => return None
  }
  let (second, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, 'Z') {
    Some(next) => next
    None => return None
  }
  // Keep jq 1.8.2's suffix behavior, but reject whitespace-only suffixes as upstream does.
  if pos < s.length() {
    let mut suffix_pos = pos
    while suffix_pos < s.length() {
      let next = s.unsafe_get(suffix_pos).to_int()
      if next != ' '.to_int() &&
        next != '\t'.to_int() &&
        next != '\n'.to_int() &&
        next != '\r'.to_int() &&
        next != '\u{000B}'.to_int() &&
        next != '\u{000C}'.to_int() {
        break
      }
      suffix_pos += 1
    }
    if suffix_pos == pos || suffix_pos == s.length() {
      return None
    }
  }
  if month < 1 ||
    month > 12 ||
    day < 1 ||
    day > 31 ||
    hour > 23 ||
    minute > 59 ||
    second > 61 {
    return None
  }
  Some(
    datetime_components_to_epoch_seconds(
      year,
      month,
      day,
      hour,
      minute,
      second.to_double(),
    ),
  )
}

///|
fn fromdate_iso8601_json(input : Value) -> Value raise EvalError {
  match input {
    String(s) =>
      match parse_jq_182_fromdate_seconds(s) {
        Some(seconds) => json_number_value(seconds)
        None =>
          raise TypeError(
            "date \"" + s + "\" does not match format \"%Y-%m-%dT%H:%M:%SZ\"",
          )
      }
    _ => raise TypeError("strptime/1 requires string inputs and arguments")
  }
}

///|
fn positive_mod_int(a : Int32, m : Int32) -> Int32 {
  let r = a % m
  if r < 0 {
    r + m
  } else {
    r
  }
}

///|
fn civil_from_days(z : Int32) -> (Int32, Int32, Int32) {
  let shifted = z + 719468
  let era = if shifted >= 0 {
    shifted / 146097
  } else {
    (shifted - 146096) / 146097
  }
  let day_of_era = shifted - era * 146097
  let year_of_era = (
      day_of_era - day_of_era / 1460 + day_of_era / 36524 - day_of_era / 146096
    ) /
    365
  let year_base = year_of_era + era * 400
  let day_of_year = day_of_era -
    (365 * year_of_era + year_of_era / 4 - year_of_era / 100)
  let month_prime = (5 * day_of_year + 2) / 153
  let day = day_of_year - (153 * month_prime + 2) / 5 + 1
  let month = month_prime + (if month_prime < 10 { 3 } else { -9 })
  let year = year_base + (if month <= 2 { 1 } else { 0 })
  (year, month, day)
}

///|
fn day_of_year_from_date(year : Int32, month : Int32, day : Int32) -> Int32 {
  days_from_civil(year, month, day) - days_from_civil(year, 1, 1)
}

///|
fn epoch_seconds_to_datetime_components(
  seconds : Double,
) -> (Int32, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  // January 1 of years INT_MIN + 1900 and INT_MAX + 1. The struct tm year
  // (relative to 1900) and the calendar year must both fit in Int32.
  guard seconds >= -67_768_040_609_740_800.0 &&
    seconds < 67_767_976_233_532_800.0 else {
    raise TypeError(
      "error converting number of seconds since epoch to datetime",
    )
  }
  // Gregorian dates and weekdays repeat every 400 years (146097 days).
  let cycle_seconds = 146097L * 86400L
  let whole = seconds.floor()
  let cycles = whole.to_int64() / cycle_seconds
  let remainder = (whole.to_int64() % cycle_seconds).to_double()
  let days = (remainder / 86400.0).floor().to_int()
  let seconds_of_day = remainder -
    days.to_double() * 86400.0 +
    (seconds - whole)
  let hour = (seconds_of_day / 3600.0).floor().to_int()
  let minute = ((seconds_of_day - hour.to_double() * 3600.0) / 60.0)
    .floor()
    .to_int()
  let second = seconds_of_day -
    hour.to_double() * 3600.0 -
    minute.to_double() * 60.0
  let (cycle_year, month, day) = civil_from_days(days)
  let year = (cycle_year.to_int64() + cycles * 400L).to_int()
  let day_of_year = day_of_year_from_date(cycle_year, month, day)
  let day_of_week = positive_mod_int(days + 4, 7)
  (year, month, day, hour, minute, second, day_of_week, day_of_year)
}

///|
fn datetime_component_number_required(
  a : Array[Value],
  index : Int32,
  fn_name : String,
) -> Double raise EvalError {
  if index >= a.length() {
    raise TypeError(fn_name + " requires parsed datetime inputs")
  }
  match a[index] {
    Number(n, _) => n
    _ => raise TypeError(fn_name + " requires parsed datetime inputs")
  }
}

///|
fn datetime_component_number_default(
  a : Array[Value],
  index : Int32,
  default_ : Double,
  fn_name : String,
) -> Double raise EvalError {
  if index >= a.length() {
    return default_
  }
  match a[index] {
    Number(n, _) => n
    _ => raise TypeError(fn_name + " requires parsed datetime inputs")
  }
}

///|
fn datetime_component_int_required(
  a : Array[Value],
  index : Int32,
  fn_name : String,
) -> Int32 raise EvalError {
  datetime_component_number_required(a, index, fn_name).floor().to_int()
}

///|
fn datetime_component_int_default(
  a : Array[Value],
  index : Int32,
  default_ : Int32,
  fn_name : String,
) -> Int32 raise EvalError {
  datetime_component_number_default(a, index, default_.to_double(), fn_name)
  .floor()
  .to_int()
}

///|
fn parse_datetime_array_input(
  input : Value,
  fn_name : String,
  min_day~ : Int32 = 1,
) -> (Int32, Int32, Int32, Int32, Int32, Double) raise EvalError {
  match input {
    Array(a) => {
      if a.length() < 3 {
        raise TypeError(fn_name + " requires parsed datetime inputs")
      }
      let year = datetime_component_int_required(a, 0, fn_name)
      let month_zero_based = datetime_component_int_required(a, 1, fn_name)
      let day = datetime_component_int_required(a, 2, fn_name)
      let hour = datetime_component_int_default(a, 3, 0, fn_name)
      let minute = datetime_component_int_default(a, 4, 0, fn_name)
      let second = datetime_component_number_default(a, 5, 0.0, fn_name)

      let month = month_zero_based + 1
      if month < 1 || month > 12 {
        raise TypeError(fn_name + " requires parsed datetime inputs")
      }
      let max_day = days_in_month(year, month)
      if day < min_day || day > max_day {
        raise TypeError(fn_name + " requires parsed datetime inputs")
      }
      if hour < 0 || hour > 23 || minute < 0 || minute > 59 {
        raise TypeError(fn_name + " requires parsed datetime inputs")
      }
      if second < 0.0 || second >= 60.0 {
        raise TypeError(fn_name + " requires parsed datetime inputs")
      }

      (year, month, day, hour, minute, second)
    }
    _ => raise TypeError(fn_name + " requires parsed datetime inputs")
  }
}

///|
fn datetime_input_to_format_components(
  input : Value,
  fn_name : String,
) -> (Int32, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  match input {
    Number(seconds, _) => epoch_seconds_to_datetime_components(seconds)
    Array(_) => {
      let (year, month, day, hour, minute, second) = parse_datetime_array_input(
        input, fn_name,
      )
      let days = days_from_civil(year, month, day)
      let day_of_week = positive_mod_int(days + 4, 7)
      let day_of_year = day_of_year_from_date(year, month, day)
      (year, month, day, hour, minute, second, day_of_week, day_of_year)
    }
    _ => raise TypeError(fn_name + " requires parsed datetime inputs")
  }
}

///|
fn datetime_components_to_epoch_seconds(
  year : Int32,
  month : Int32,
  day : Int32,
  hour : Int32,
  minute : Int32,
  second : Double,
) -> Double {
  let days = days_from_civil(year, month, day).to_double()
  days * 86400.0 +
  hour.to_double() * 3600.0 +
  minute.to_double() * 60.0 +
  second
}

///|
fn datetime_components_to_json_array(
  year : Int32,
  month : Int32,
  day : Int32,
  hour : Int32,
  minute : Int32,
  second : Double,
  day_of_week : Int32,
  day_of_year : Int32,
) -> Value {
  Value::array([
    json_number_value(year.to_double()),
    json_number_value((month - 1).to_double()),
    json_number_value(day.to_double()),
    json_number_value(hour.to_double()),
    json_number_value(minute.to_double()),
    json_number_value(second),
    json_number_value(day_of_week.to_double()),
    json_number_value(day_of_year.to_double()),
  ])
}

///|
fn weekday_name_english(day_of_week : Int32) -> String {
  match positive_mod_int(day_of_week, 7) {
    0 => "Sunday"
    1 => "Monday"
    2 => "Tuesday"
    3 => "Wednesday"
    4 => "Thursday"
    5 => "Friday"
    _ => "Saturday"
  }
}

///|
fn month_name_english(month : Int32) -> String {
  match month {
    1 => "January"
    2 => "February"
    3 => "March"
    4 => "April"
    5 => "May"
    6 => "June"
    7 => "July"
    8 => "August"
    9 => "September"
    10 => "October"
    11 => "November"
    _ => "December"
  }
}

///|
fn format_two_digits_zero(n : Int32) -> String {
  if n < 10 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn format_two_digits_space(n : Int32) -> String {
  if n < 10 {
    " " + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn format_datetime_with_strftime_pattern(
  pattern : String,
  fn_name : String,
  year : Int32,
  month : Int32,
  day : Int32,
  hour : Int32,
  minute : Int32,
  second : Double,
  day_of_week : Int32,
  day_of_year : Int32,
) -> String raise EvalError {
  let second_int = second.floor().to_int()
  let sb = StringBuilder()
  let mut fully_supported = true
  let mut i = 0
  while i < pattern.length() {
    let ch = pattern.unsafe_get(i).to_int().unsafe_to_char()
    if ch != '%' {
      sb.write_char(ch)
      i += 1
      continue
    }
    if i + 1 >= pattern.length() {
      sb.write_char('%')
      i += 1
      continue
    }
    let token = pattern.unsafe_get(i + 1).to_int().unsafe_to_char()
    match token {
      '%' => sb.write_char('%')
      'Y' => sb.write_string(year.to_string())
      'm' => sb.write_string(format_two_digits_zero(month))
      'd' => sb.write_string(format_two_digits_zero(day))
      'e' => sb.write_string(format_two_digits_space(day))
      'H' => sb.write_string(format_two_digits_zero(hour))
      'M' => sb.write_string(format_two_digits_zero(minute))
      'S' => sb.write_string(format_two_digits_zero(second_int))
      'A' => sb.write_string(weekday_name_english(day_of_week))
      'B' => sb.write_string(month_name_english(month))
      _ => {
        fully_supported = false
        sb.write_char('%')
        sb.write_char(token)
      }
    }
    i += 2
  }
  let fallback = sb.to_string()
  let formatted = if fully_supported {
    fallback
  } else {
    match
      strftime_locale_format(
        pattern, year, month, day, hour, minute, second_int, day_of_week, day_of_year,
      ) {
      Some(localized) => localized
      None => fallback
    }
  }
  // jq prepends one byte and allocates pattern UTF-8 bytes plus 101 bytes.
  if builtin_utf8_byte_length(formatted) >=
    builtin_utf8_byte_length(pattern) + 100 {
    raise TypeError(fn_name + ": result too long")
  }
  formatted
}

///|
fn strptime_utc_components(
  input : String,
  pattern : String,
) -> (Int32, Int32, Int32, Int32, Int32, Double, Int32, Int32)? raise EvalError {
  if pattern == "%Y-%m-%dT%H:%M:%SZ" {
    return match parse_rfc3339_utc_seconds(input) {
      Some(seconds) => Some(epoch_seconds_to_datetime_components(seconds))
      None => None
    }
  }
  // Upstream #3679 starts from January 1, 1900, including for time-only formats.
  let fields = [1900, 1, 1, 0, 0, 0]
  let mut pos = 0
  let mut pattern_pos = 0
  while pattern_pos < pattern.length() {
    let ch = pattern.unsafe_get(pattern_pos).to_int().unsafe_to_char()
    pattern_pos += 1
    if ch != '%' {
      pos = match parse_date_separator(input, pos, ch) {
        Some(next) => next
        None => return None
      }
      continue
    }
    guard pattern_pos < pattern.length() else { return None }
    let directive = pattern.unsafe_get(pattern_pos).to_int().unsafe_to_char()
    pattern_pos += 1
    if directive == '%' {
      pos = match parse_date_separator(input, pos, '%') {
        Some(next) => next
        None => return None
      }
      continue
    }
    let (field, width) = match directive {
      'Y' => (0, 4)
      'm' => (1, 2)
      'd' => (2, 2)
      'H' => (3, 2)
      'M' => (4, 2)
      'S' => (5, 2)
      _ => return None
    }
    let (value, next) = match parse_date_digits(input, pos, width) {
      Some(parsed) => parsed
      None => return None
    }
    fields[field] = value
    pos = next
  }
  guard pos == input.length() &&
    fields[1] >= 1 &&
    fields[1] <= 12 &&
    fields[2] >= 1 &&
    fields[2] <= days_in_month(fields[0], fields[1]) &&
    fields[3] <= 23 &&
    fields[4] <= 59 &&
    fields[5] <= 59 else {
    return None
  }
  Some(
    epoch_seconds_to_datetime_components(
      datetime_components_to_epoch_seconds(
        fields[0],
        fields[1],
        fields[2],
        fields[3],
        fields[4],
        fields[5].to_double(),
      ),
    ),
  )
}

///|
fn gmtime_json(input : Value) -> Value raise EvalError {
  match input {
    Number(seconds, _) => {
      let (year, month, day, hour, minute, second, day_of_week, day_of_year) = epoch_seconds_to_datetime_components(
        seconds,
      )
      datetime_components_to_json_array(
        year, month, day, hour, minute, second, day_of_week, day_of_year,
      )
    }
    _ => raise TypeError("gmtime requires numeric inputs")
  }
}

///|
fn local_datetime_json(
  runtime : RuntimeContext,
  input : Value,
) -> Value raise EvalError {
  match input {
    Number(seconds, _) =>
      match runtime.host.local_datetime_for(seconds) {
        Some(dt) =>
          datetime_components_to_json_array(
            dt.year,
            dt.month,
            dt.day,
            dt.hour,
            dt.minute,
            dt.second,
            dt.day_of_week,
            dt.day_of_year,
          )
        None => gmtime_json(input)
      }
    _ => raise TypeError("localtime requires numeric inputs")
  }
}

///|
fn datetime_input_to_local_format_components(
  runtime : RuntimeContext,
  input : Value,
  fn_name : String,
) -> (Int32, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  match input {
    Number(seconds, _) =>
      match runtime.host.local_datetime_for(seconds) {
        Some(dt) =>
          (
            dt.year,
            dt.month,
            dt.day,
            dt.hour,
            dt.minute,
            dt.second,
            dt.day_of_week,
            dt.day_of_year,
          )
        None => epoch_seconds_to_datetime_components(seconds)
      }
    _ => datetime_input_to_format_components(input, fn_name)
  }
}

///|
fn todate_iso8601_json(input : Value) -> Value raise EvalError {
  let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_format_components(
    input, "strftime/1",
  )
  Value::string(
    format_datetime_with_strftime_pattern(
      "%Y-%m-%dT%H:%M:%SZ", "strftime/1", year, month, day, hour, minute, second,
      day_of_week, day_of_year,
    ),
  )
}

///|
fn mktime_json(input : Value) -> Value raise EvalError {
  match input {
    Array(a) => {
      let fields = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
      let count = if a.length() < 8 { a.length() } else { 8 }
      for i in 0..<count {
        match a[i] {
          Number(n, _) => {
            if n != n || n == @double.infinity || n == @double.neg_infinity {
              raise TypeError("mktime requires parsed datetime inputs")
            }
            fields[i] = n.trunc()
          }
          _ => raise TypeError("mktime requires parsed datetime inputs")
        }
      }
      fields[0] = fields[0] - 1900.0
      carry_time_field(fields, 5, 4, 60.0, 1.0)
      carry_time_field(fields, 4, 3, 60.0, 1.0)
      carry_time_field(fields, 3, 2, 24.0, 1.0)
      // Every 400 years of the Gregorian calendar have 146097 days.
      carry_time_field(fields, 2, 0, 146097.0, 400.0)
      carry_time_field(fields, 1, 0, 12.0, 1.0)
      for i in 0..<6 {
        let d = fields[i]
        if d < int32_min_double || d > int32_max_double {
          raise TypeError("mktime requires parsed datetime inputs")
        }
      }
      let tm_year = fields[0].to_int64()
      let mon = fields[1].to_int64()
      let mday = fields[2].to_int64()
      let hour = fields[3].to_int64()
      let minute = fields[4].to_int64()
      let second = fields[5]
      let total_months = (tm_year + 1900L) * 12L + mon
      let year = floor_div_i64(total_months, 12L)
      let month = total_months - year * 12L + 1L
      let days = days_from_civil_i64(year, month, 1L) + (mday - 1L)
      let seconds = (days * 86400L + hour * 3600L + minute * 60L).to_double() +
        second
      json_number_value(seconds)
    }
    _ => raise TypeError("mktime requires parsed datetime inputs")
  }
}

///|
fn dispatch_numeric_builtin(
  runtime : RuntimeContext,
  name : String,
  args : Array[Filter],
  input : Value,
  env : Map[String, Value],
) -> Array[Value]? raise EvalError {
  match name {
    "__neg" =>
      if args.length() != 1 {
        raise UnknownFunction("__neg")
      } else {
        let values = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for value in values {
          match value {
            Number(n, repr) => out.push(json_number_negated_value(n, repr))
            String(s) =>
              raise TypeError(
                format_filter_string_type_with_preview(s) + " cannot be negated",
              )
            _ =>
              raise TypeError(
                json_type_with_value(value) + " cannot be negated",
              )
          }
        }
        Some(out)
      }
    "pow" =>
      Some(
        execute_binary_math_builtin(runtime, "pow", args, input, env, fn(a, b) {
          @math.pow(a, b)
        }),
      )
    "atan2" =>
      Some(
        execute_binary_math_builtin(runtime, "atan2", args, input, env, fn(
          a,
          b,
        ) {
          @math.atan2(a, b)
        }),
      )
    "hypot" =>
      Some(
        execute_binary_math_builtin(runtime, "hypot", args, input, env, fn(
          a,
          b,
        ) {
          @math.hypot(a, b)
        }),
      )
    "copysign" =>
      Some(
        execute_binary_math_builtin(runtime, "copysign", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_copysign(a, b)
        }),
      )
    "drem" =>
      Some(
        execute_binary_math_builtin(runtime, "drem", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_drem(a, b)
        }),
      )
    "fdim" =>
      Some(
        execute_binary_math_builtin(runtime, "fdim", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_fdim(a, b)
        }),
      )
    "fmax" =>
      Some(
        execute_binary_math_builtin(runtime, "fmax", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_fmax(a, b)
        }),
      )
    "fmin" =>
      Some(
        execute_binary_math_builtin(runtime, "fmin", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_fmin(a, b)
        }),
      )
    "fmod" =>
      Some(
        execute_binary_math_builtin(runtime, "fmod", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_fmod(a, b)
        }),
      )
    "jn" =>
      Some(
        execute_binary_math_builtin(runtime, "jn", args, input, env, fn(a, b) {
          math_extra_jn(a, b)
        }),
      )
    "ldexp" =>
      Some(
        execute_binary_math_builtin(runtime, "ldexp", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_ldexp(a, b)
        }),
      )
    "nextafter" =>
      Some(
        execute_binary_math_builtin(runtime, "nextafter", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_nextafter(a, b)
        }),
      )
    "nexttoward" =>
      Some(
        execute_binary_math_builtin(runtime, "nexttoward", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_nexttoward(a, b)
        }),
      )
    "remainder" =>
      Some(
        execute_binary_math_builtin(runtime, "remainder", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_remainder(a, b)
        }),
      )
    "scalb" =>
      Some(
        execute_binary_math_builtin(runtime, "scalb", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_scalb(a, b)
        }),
      )
    "scalbln" =>
      Some(
        execute_binary_math_builtin(runtime, "scalbln", args, input, env, fn(
          a,
          b,
        ) {
          math_extra_scalbln(a, b)
        }),
      )
    "yn" =>
      Some(
        execute_binary_math_builtin(runtime, "yn", args, input, env, fn(a, b) {
          math_extra_yn(a, b)
        }),
      )
    "fma" =>
      Some(
        execute_ternary_math_builtin(runtime, "fma", args, input, env, fn(
          a,
          b,
          c,
        ) {
          math_extra_fma(a, b, c)
        }),
      )
    "strftime" =>
      if args.length() != 1 {
        raise UnknownFunction("strftime")
      } else {
        let formats = execute_with_runtime(runtime, args[0], input, env)
        let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_format_components(
          input, "strftime/1",
        )
        let out = []
        for format_value in formats {
          match format_value {
            String(pattern) => {
              let formatted = format_datetime_with_strftime_pattern(
                pattern, "strftime/1", year, month, day, hour, minute, second, day_of_week,
                day_of_year,
              )
              out.push(Value::string(formatted))
            }
            _ => raise TypeError("strftime/1 requires a string format")
          }
        }
        Some(out)
      }
    "strflocaltime" =>
      if args.length() != 1 {
        raise UnknownFunction("strflocaltime")
      } else {
        let formats = execute_with_runtime(runtime, args[0], input, env)
        let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_local_format_components(
          runtime, input, "strflocaltime/1",
        )
        let out = []
        for format_value in formats {
          match format_value {
            String(pattern) => {
              let formatted = format_datetime_with_strftime_pattern(
                pattern, "strflocaltime/1", year, month, day, hour, minute, second,
                day_of_week, day_of_year,
              )
              out.push(Value::string(formatted))
            }
            _ => raise TypeError("strflocaltime/1 requires a string format")
          }
        }
        Some(out)
      }
    "strptime" =>
      if args.length() != 1 {
        raise UnknownFunction("strptime")
      } else {
        let input_text = match input {
          String(s) => s
          _ => raise TypeError("strptime/1 requires string inputs")
        }
        let formats = execute_with_runtime(runtime, args[0], input, env)
        let out = []
        for format_value in formats {
          match format_value {
            String(pattern) =>
              match strptime_utc_components(input_text, pattern) {
                Some(
                  (
                    year,
                    month,
                    day,
                    hour,
                    minute,
                    second,
                    day_of_week,
                    day_of_year,
                  ),
                ) =>
                  out.push(
                    datetime_components_to_json_array(
                      year, month, day, hour, minute, second, day_of_week, day_of_year,
                    ),
                  )
                None =>
                  raise TypeError(
                    "date \"" +
                    input_text +
                    "\" does not match format \"" +
                    pattern +
                    "\"",
                  )
              }
            _ => raise TypeError("strptime/1 requires a string format")
          }
        }
        Some(out)
      }
    "fromdate" | "fromdateiso8601" =>
      if args.length() != 0 {
        raise UnknownFunction(name)
      } else {
        Some([fromdate_iso8601_json(input)])
      }
    "env" =>
      if args.length() != 0 {
        raise UnknownFunction("env")
      } else {
        Some([Value::object(Map([]))])
      }
    "range" =>
      if args.length() == 0 || args.length() > 3 {
        raise UnknownFunction("range")
      } else {
        let starts = if args.length() == 1 {
          [Value::number(0.0)]
        } else {
          execute_with_runtime(runtime, args[0], input, env)
        }
        let ends = if args.length() == 1 {
          execute_with_runtime(runtime, args[0], input, env)
        } else {
          execute_with_runtime(runtime, args[1], input, env)
        }
        let steps = if args.length() >= 3 {
          execute_with_runtime(runtime, args[2], input, env)
        } else {
          [Value::number(1.0)]
        }
        let out = []
        for start_value in starts {
          for end_value in ends {
            for step_value in steps {
              if args.length() == 3 {
                append_stepped_range_outputs(
                  out, start_value, end_value, step_value,
                )
              } else {
                let start = range_bound_number(start_value)
                let end = range_bound_number(end_value)
                append_range_outputs(out, start, end, 1.0)
              }
            }
          }
        }
        Some(out)
      }
    _ => None
  }
}
