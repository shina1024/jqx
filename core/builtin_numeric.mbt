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
fn parse_date_separator(
  s : String,
  pos : Int32,
  separator : Char,
  basic~ : Bool = false,
) -> Int32? {
  if basic {
    return Some(pos)
  }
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
  let signed = s.has_prefix("+") || s.has_prefix("-")
  let (magnitude, pos) = match
    parse_date_digits(s, if signed { 1 } else { 0 }, if signed { 6 } else { 4 }) {
    Some(fields) => fields
    None => return None
  }
  if signed && pos != 7 {
    return None
  }
  let year = if s.has_prefix("-") { -magnitude } else { magnitude }
  let basic = signed &&
    s.length() == 19 &&
    parse_date_separator(s, pos, '-') is None
  let pos = match parse_date_separator(s, pos, '-', basic~) {
    Some(next) => next
    None => return None
  }
  let (month, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, '-', basic~) {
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
  let pos = match parse_date_separator(s, pos, ':', basic~) {
    Some(next) => next
    None => return None
  }
  let (minute, pos) = match parse_date_digits(s, pos, 2) {
    Some(fields) => fields
    None => return None
  }
  let pos = match parse_date_separator(s, pos, ':', basic~) {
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
      year.to_int64(),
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
) -> (Int64, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  guard seconds >= -67_768_040_609_740_800.0 &&
    seconds < 67_768_036_191_676_800.0 else {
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
  let year = cycle_year.to_int64() + cycles * 400L
  let day_of_year = day_of_year_from_date(cycle_year, month, day)
  let day_of_week = positive_mod_int(days + 4, 7)
  (year, month, day, hour, minute, second, day_of_week, day_of_year)
}

///|
fn normalize_datetime_array_components(
  a : Array[Value],
  fn_name : String,
) -> (Int64, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  let fields = [1900.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  let count = if a.length() < 6 { a.length() } else { 6 }
  for i in 0..<count {
    match a[i] {
      Number(n, _) => {
        if n != n || n == @double.infinity || n == @double.neg_infinity {
          raise TypeError(fn_name + " requires parsed datetime inputs")
        }
        fields[i] = n.trunc()
      }
      _ => raise TypeError(fn_name + " requires parsed datetime inputs")
    }
  }
  carry_time_field(fields, 5, 4, 60.0, 1.0)
  carry_time_field(fields, 4, 3, 60.0, 1.0)
  carry_time_field(fields, 3, 2, 24.0, 1.0)
  for i in 0..<6 {
    let d = if i == 0 { fields[i] - 1900.0 } else { fields[i] }
    if d < int32_min_double || d > int32_max_double {
      raise TypeError(fn_name + " requires parsed datetime inputs")
    }
  }
  let total_months = fields[0].to_int64() * 12L + fields[1].to_int64()
  let year = floor_div_i64(total_months, 12L)
  let month_zero = total_months - year * 12L
  let days = days_from_civil_i64(year, month_zero + 1L, 1L) +
    (fields[2].to_int64() - 1L)
  let total_seconds = days * 86400L +
    fields[3].to_int64() * 3600L +
    fields[4].to_int64() * 60L +
    fields[5].to_int64()
  epoch_seconds_to_datetime_components(total_seconds.to_double())
}

///|
fn datetime_input_to_format_components(
  input : Value,
  fn_name : String,
) -> (Int64, Int32, Int32, Int32, Int32, Double, Int32, Int32) raise EvalError {
  match input {
    Number(seconds, _) => epoch_seconds_to_datetime_components(seconds)
    Array(a) => normalize_datetime_array_components(a, fn_name)
    _ => raise TypeError(fn_name + " requires parsed datetime inputs")
  }
}

///|
fn datetime_components_to_epoch_seconds(
  year : Int64,
  month : Int32,
  day : Int32,
  hour : Int32,
  minute : Int32,
  second : Double,
) -> Double {
  let days = days_from_civil_i64(year, month.to_int64(), day.to_int64()).to_double()
  days * 86400.0 +
  hour.to_double() * 3600.0 +
  minute.to_double() * 60.0 +
  second
}

///|
fn datetime_components_to_json_array(
  year : Int64,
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
fn weekday_abbr_english(day_of_week : Int32) -> String {
  match positive_mod_int(day_of_week, 7) {
    0 => "Sun"
    1 => "Mon"
    2 => "Tue"
    3 => "Wed"
    4 => "Thu"
    5 => "Fri"
    _ => "Sat"
  }
}

///|
fn month_abbr_english(month : Int32) -> String {
  match month {
    1 => "Jan"
    2 => "Feb"
    3 => "Mar"
    4 => "Apr"
    5 => "May"
    6 => "Jun"
    7 => "Jul"
    8 => "Aug"
    9 => "Sep"
    10 => "Oct"
    11 => "Nov"
    _ => "Dec"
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
fn format_three_digits_zero(n : Int32) -> String {
  if n < 10 {
    "00" + n.to_string()
  } else if n < 100 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn is_ascii_whitespace_char(ch : Char) -> Bool {
  let code = ch.to_int()
  code == ' '.to_int() ||
  code == '\t'.to_int() ||
  code == '\n'.to_int() ||
  code == '\r'.to_int() ||
  code == '\u{000B}'.to_int() ||
  code == '\u{000C}'.to_int()
}

///|
fn format_utc_offset(offset_seconds : Int32) -> String {
  let negative = offset_seconds < 0
  let absolute = if negative { -offset_seconds } else { offset_seconds }
  let hours = absolute / 3600
  let minutes = absolute % 3600 / 60
  let sign = if negative { "-" } else { "+" }
  sign + format_two_digits_zero(hours) + format_two_digits_zero(minutes)
}

///|
fn iso_week_year_and_number(
  year : Int64,
  month : Int32,
  day : Int32,
  day_of_week : Int32,
) -> (Int64, Int32) {
  let days = days_from_civil_i64(year, month.to_int64(), day.to_int64())
  let iso_wday = if day_of_week == 0 { 7L } else { day_of_week.to_int64() }
  let thursday_days = days + (4L - iso_wday)
  let jan1 = days_from_civil_i64(year, 1L, 1L)
  let next_jan1 = days_from_civil_i64(year + 1L, 1L, 1L)
  let iso_year = if thursday_days < jan1 {
    year - 1L
  } else if thursday_days >= next_jan1 {
    year + 1L
  } else {
    year
  }
  let iso_jan1 = days_from_civil_i64(iso_year, 1L, 1L)
  let week = ((thursday_days - iso_jan1) / 7L + 1L).to_int()
  (iso_year, week)
}

///|
fn week_number_u(
  year : Int32,
  month : Int32,
  day : Int32,
  day_of_week : Int32,
) -> Int32 {
  let yday = day_of_year_from_date(year, month, day)
  (yday + 7 - positive_mod_int(day_of_week, 7)) / 7
}

///|
fn week_number_w(
  year : Int32,
  month : Int32,
  day : Int32,
  day_of_week : Int32,
) -> Int32 {
  let yday = day_of_year_from_date(year, month, day)
  let monday_based = positive_mod_int(day_of_week + 6, 7)
  (yday + 7 - monday_based) / 7
}

///|
priv struct StrftimeContext {
  year : Int64
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Double
  day_of_week : Int32
  day_of_year : Int32
  utc_offset_seconds : Int32
  zone_name : String
  epoch_seconds : Int64
}

///|
fn write_strftime_directive(
  sb : StringBuilder,
  directive : Char,
  ctx : StrftimeContext,
) -> Bool {
  let hour12 = if ctx.hour % 12 == 0 { 12 } else { ctx.hour % 12 }
  let second_int = ctx.second.floor().to_int()
  let iso_weekday = if ctx.day_of_week == 0 { 7 } else { ctx.day_of_week }
  match directive {
    '%' => sb.write_char('%')
    'a' => sb.write_string(weekday_abbr_english(ctx.day_of_week))
    'A' => sb.write_string(weekday_name_english(ctx.day_of_week))
    'b' | 'h' => sb.write_string(month_abbr_english(ctx.month))
    'B' => sb.write_string(month_name_english(ctx.month))
    'c' => {
      sb.write_string(weekday_abbr_english(ctx.day_of_week))
      sb.write_char(' ')
      sb.write_string(month_abbr_english(ctx.month))
      sb.write_char(' ')
      sb.write_string(format_two_digits_space(ctx.day))
      sb.write_char(' ')
      sb.write_string(format_two_digits_zero(ctx.hour))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(ctx.minute))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(second_int))
      sb.write_char(' ')
      sb.write_string(ctx.year.to_string())
    }
    'C' => sb.write_string(floor_div_i64(ctx.year, 100L).to_int().to_string())
    'd' => sb.write_string(format_two_digits_zero(ctx.day))
    'D' | 'x' => {
      sb.write_string(format_two_digits_zero(ctx.month))
      sb.write_char('/')
      sb.write_string(format_two_digits_zero(ctx.day))
      sb.write_char('/')
      sb.write_string(
        format_two_digits_zero(
          positive_mod_int((ctx.year % 100L).to_int(), 100),
        ),
      )
    }
    'e' => sb.write_string(format_two_digits_space(ctx.day))
    'F' => {
      sb.write_string(ctx.year.to_string())
      sb.write_char('-')
      sb.write_string(format_two_digits_zero(ctx.month))
      sb.write_char('-')
      sb.write_string(format_two_digits_zero(ctx.day))
    }
    'g' => {
      let (iso_year, _) = iso_week_year_and_number(
        ctx.year,
        ctx.month,
        ctx.day,
        ctx.day_of_week,
      )
      sb.write_string(
        format_two_digits_zero(
          positive_mod_int((iso_year % 100L).to_int(), 100),
        ),
      )
    }
    'G' => {
      let (iso_year, _) = iso_week_year_and_number(
        ctx.year,
        ctx.month,
        ctx.day,
        ctx.day_of_week,
      )
      sb.write_string(iso_year.to_string())
    }
    'H' => sb.write_string(format_two_digits_zero(ctx.hour))
    'I' => sb.write_string(format_two_digits_zero(hour12))
    'j' => sb.write_string(format_three_digits_zero(ctx.day_of_year + 1))
    'k' => sb.write_string(format_two_digits_space(ctx.hour))
    'l' => sb.write_string(format_two_digits_space(hour12))
    'm' => sb.write_string(format_two_digits_zero(ctx.month))
    'M' => sb.write_string(format_two_digits_zero(ctx.minute))
    'n' => sb.write_char('\n')
    'p' => sb.write_string(if ctx.hour < 12 { "AM" } else { "PM" })
    'P' => sb.write_string(if ctx.hour < 12 { "am" } else { "pm" })
    'r' => {
      sb.write_string(format_two_digits_zero(hour12))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(ctx.minute))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(second_int))
      sb.write_char(' ')
      sb.write_string(if ctx.hour < 12 { "AM" } else { "PM" })
    }
    'R' => {
      sb.write_string(format_two_digits_zero(ctx.hour))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(ctx.minute))
    }
    's' => sb.write_string(ctx.epoch_seconds.to_string())
    'S' => sb.write_string(format_two_digits_zero(second_int))
    't' => sb.write_char('\t')
    'T' | 'X' => {
      sb.write_string(format_two_digits_zero(ctx.hour))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(ctx.minute))
      sb.write_char(':')
      sb.write_string(format_two_digits_zero(second_int))
    }
    'u' => sb.write_string(iso_weekday.to_string())
    'U' =>
      sb.write_string(
        format_two_digits_zero(
          week_number_u(
            (ctx.year % 400L).to_int(),
            ctx.month,
            ctx.day,
            ctx.day_of_week,
          ),
        ),
      )
    'V' => {
      let (_, week) = iso_week_year_and_number(
        ctx.year,
        ctx.month,
        ctx.day,
        ctx.day_of_week,
      )
      sb.write_string(format_two_digits_zero(week))
    }
    'w' => sb.write_string(positive_mod_int(ctx.day_of_week, 7).to_string())
    'W' =>
      sb.write_string(
        format_two_digits_zero(
          week_number_w(
            (ctx.year % 400L).to_int(),
            ctx.month,
            ctx.day,
            ctx.day_of_week,
          ),
        ),
      )
    'y' =>
      sb.write_string(
        format_two_digits_zero(
          positive_mod_int((ctx.year % 100L).to_int(), 100),
        ),
      )
    'Y' => sb.write_string(ctx.year.to_string())
    'z' => sb.write_string(format_utc_offset(ctx.utc_offset_seconds))
    'Z' => sb.write_string(ctx.zone_name)
    _ => return false
  }
  true
}

///|
fn strftime_e_modifier_accepts(directive : Char) -> Bool {
  directive == 'c' ||
  directive == 'C' ||
  directive == 'x' ||
  directive == 'X' ||
  directive == 'y' ||
  directive == 'Y'
}

///|
fn strftime_o_modifier_accepts(directive : Char) -> Bool {
  directive == 'd' ||
  directive == 'e' ||
  directive == 'H' ||
  directive == 'I' ||
  directive == 'm' ||
  directive == 'M' ||
  directive == 'S' ||
  directive == 'u' ||
  directive == 'U' ||
  directive == 'V' ||
  directive == 'w' ||
  directive == 'W' ||
  directive == 'y'
}

///|
fn format_datetime_with_strftime_pattern(
  pattern : String,
  fn_name : String,
  ctx : StrftimeContext,
) -> String raise EvalError {
  if pattern.contains("\u{0000}") {
    raise TypeError(fn_name + " cannot handle strings containing NUL")
  }
  let sb = StringBuilder()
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
    let mut token_index = i + 1
    let first = pattern.unsafe_get(token_index).to_int().unsafe_to_char()
    let mut modifier = '\u{0000}'
    if first == 'E' || first == 'O' {
      modifier = first
      if token_index + 1 >= pattern.length() {
        sb.write_char('%')
        sb.write_char(first)
        i = token_index + 1
        continue
      }
      token_index += 1
    }
    let token = pattern.unsafe_get(token_index).to_int().unsafe_to_char()
    let handled = if modifier == '\u{0000}' {
      write_strftime_directive(sb, token, ctx)
    } else if modifier == 'E' {
      if strftime_e_modifier_accepts(token) {
        write_strftime_directive(sb, token, ctx)
      } else {
        false
      }
    } else if strftime_o_modifier_accepts(token) {
      write_strftime_directive(sb, token, ctx)
    } else {
      false
    }
    if !handled {
      sb.write_char('%')
      if modifier != '\u{0000}' {
        sb.write_char(modifier)
      }
      sb.write_char(token)
    }
    i = token_index + 1
  }
  let formatted = sb.to_string()
  // jq prepends one byte and allocates pattern UTF-8 bytes plus 101 bytes.
  if builtin_utf8_byte_length(formatted) >=
    builtin_utf8_byte_length(pattern) + 100 {
    raise TypeError(fn_name + ": result too long")
  }
  formatted
}

///|
priv struct ParsedDateTime {
  year : Int64
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Double
  day_of_week : Int32
  day_of_year : Int32
  suffix : String?
}

///|
priv struct StrptimeState {
  mut month : Int32
  mut day : Int32
  mut hour_value : Int32
  mut hour_is_12 : Bool
  mut minute : Int32
  mut second : Double
  mut am_pm : Int32?
  mut day_of_week : Int32?
  mut day_of_year : Int32?
  mut full_year : Int64?
  mut century : Int32?
  mut short_year : Int32?
  mut week_u : Int32?
  mut week_w : Int32?
  mut year_specified : Bool
  mut yday_derives_date : Bool
}

///|
fn strptime_state_new() -> StrptimeState {
  {
    month: 1,
    day: 1,
    hour_value: 0,
    hour_is_12: false,
    minute: 0,
    second: 0.0,
    am_pm: None,
    day_of_week: None,
    day_of_year: None,
    full_year: None,
    century: None,
    short_year: None,
    week_u: None,
    week_w: None,
    year_specified: false,
    yday_derives_date: false,
  }
}

///|
let strptime_weekday_full_names : Array[String] = [
  "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
]

///|
let strptime_weekday_abbr_names : Array[String] = [
  "sun", "mon", "tue", "wed", "thu", "fri", "sat",
]

///|
let strptime_month_full_names : Array[String] = [
  "january", "february", "march", "april", "may", "june", "july", "august", "september",
  "october", "november", "december",
]

///|
let strptime_month_abbr_names : Array[String] = [
  "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
]

///|
fn skip_strptime_ws(input : String, start : Int32) -> Int32 {
  let mut pos = start
  while pos < input.length() &&
        is_ascii_whitespace_char(
          input.unsafe_get(pos).to_int().unsafe_to_char(),
        ) {
    pos += 1
  }
  pos
}

///|
fn strptime_parse_number(
  input : String,
  start : Int32,
  max_digits : Int32,
) -> (Int32, Int32)? {
  let mut pos = skip_strptime_ws(input, start)
  let digit_start = pos
  let mut value = 0
  while pos < input.length() && pos - digit_start < max_digits {
    let code = input.unsafe_get(pos).to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      break
    }
    value = value * 10 + (code - '0'.to_int())
    pos += 1
  }
  if pos == digit_start {
    None
  } else {
    Some((value, pos))
  }
}

///|
fn strptime_parse_fixed_digits(
  input : String,
  start : Int32,
  count : Int32,
) -> (Int32, Int32)? {
  if start < 0 || start + count > input.length() {
    return None
  }
  let mut value = 0
  for i in 0..<count {
    let code = input.unsafe_get(start + i).to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      return None
    }
    value = value * 10 + (code - '0'.to_int())
  }
  Some((value, start + count))
}

///|
fn strptime_parse_epoch_seconds(
  input : String,
  start : Int32,
) -> (Int64, Int32)? {
  let mut pos = start
  let mut value = 0L
  let mut count = 0
  while pos < input.length() {
    let code = input.unsafe_get(pos).to_int()
    if code < '0'.to_int() || code > '9'.to_int() {
      break
    }
    if count >= 18 {
      return None
    }
    value = value * 10L + (code - '0'.to_int()).to_int64()
    count += 1
    pos += 1
  }
  if count == 0 {
    None
  } else {
    Some((value, pos))
  }
}

///|
fn ascii_case_insensitive_match_at(
  input : String,
  pos : Int32,
  target : String,
) -> Bool {
  if pos < 0 || pos + target.length() > input.length() {
    return false
  }
  let mut i = 0
  while i < target.length() {
    let left = parse_ascii_downcase_char(
      input.unsafe_get(pos + i).to_int().unsafe_to_char(),
    )
    let right = target.unsafe_get(i).to_int().unsafe_to_char()
    if left != right {
      return false
    }
    i += 1
  }
  true
}

///|
fn strptime_match_name(
  input : String,
  pos : Int32,
  full_names : Array[String],
  abbr_names : Array[String],
) -> (Int32, Int32)? {
  for i in 0..<full_names.length() {
    if ascii_case_insensitive_match_at(input, pos, full_names[i]) {
      return Some((i, pos + full_names[i].length()))
    }
  }
  for i in 0..<abbr_names.length() {
    if ascii_case_insensitive_match_at(input, pos, abbr_names[i]) {
      return Some((i, pos + abbr_names[i].length()))
    }
  }
  None
}

///|
fn strptime_match_literal(input : String, pos : Int32, ch : Char) -> Int32? {
  if is_ascii_whitespace_char(ch) {
    return Some(skip_strptime_ws(input, pos))
  }
  if pos < input.length() && input.unsafe_get(pos).to_int() == ch.to_int() {
    Some(pos + 1)
  } else {
    None
  }
}

///|
fn strptime_parse_z(input : String, start : Int32) -> Int32? {
  if start >= input.length() {
    return None
  }
  let first = input.unsafe_get(start).to_int().unsafe_to_char()
  if first == 'Z' {
    return Some(start + 1)
  }
  if first != '+' && first != '-' {
    return None
  }
  let (hour, after_hour) = match
    strptime_parse_fixed_digits(input, start + 1, 2) {
    Some(parsed) => parsed
    None => return None
  }
  if hour > 23 {
    return None
  }
  let mut pos = after_hour
  if pos < input.length() &&
    input.unsafe_get(pos).to_int().unsafe_to_char() == ':' {
    pos += 1
    let (minute, after_minute) = match
      strptime_parse_fixed_digits(input, pos, 2) {
      Some(parsed) => parsed
      None => return None
    }
    if minute > 59 {
      return None
    }
    pos = after_minute
  } else if pos + 1 < input.length() {
    let next = input.unsafe_get(pos).to_int()
    if next >= '0'.to_int() && next <= '9'.to_int() {
      let (minute, after_minute) = match
        strptime_parse_fixed_digits(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if minute > 59 {
        return None
      }
      pos = after_minute
    }
  }
  Some(pos)
}

///|
fn strptime_parse_zone_name(input : String, start : Int32) -> Int32 {
  let mut pos = start
  while pos < input.length() {
    let ch = input.unsafe_get(pos).to_int().unsafe_to_char()
    let allowed = (ch >= 'A' && ch <= 'Z') ||
      (ch >= 'a' && ch <= 'z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '+' ||
      ch == '-' ||
      ch == ':' ||
      ch == '/' ||
      ch == '_'
    if !allowed {
      break
    }
    pos += 1
  }
  pos
}

///|
fn month_day_from_yday(year : Int32, yday : Int32) -> (Int32, Int32) {
  let mut month = 1
  let mut remaining = yday
  while month < 12 {
    let dim = days_in_month(year, month)
    if remaining < dim {
      return (month, remaining + 1)
    }
    remaining -= dim
    month += 1
  }
  (12, remaining + 1)
}

///|
fn strptime_apply_epoch(
  state : StrptimeState,
  runtime : RuntimeContext,
  seconds : Int64,
) -> Unit raise EvalError {
  let as_double = seconds.to_double()
  match runtime.host.local_datetime_for(as_double) {
    Some(dt) => {
      state.full_year = Some(dt.year.to_int64())
      state.century = None
      state.short_year = None
      state.month = dt.month
      state.day = dt.day
      state.hour_value = dt.hour
      state.hour_is_12 = false
      state.minute = dt.minute
      state.second = dt.second
      state.day_of_week = Some(dt.day_of_week)
      state.day_of_year = Some(dt.day_of_year)
      state.year_specified = true
      state.yday_derives_date = false
    }
    None => {
      let (year, month, day, hour, minute, second, wday, yday) = epoch_seconds_to_datetime_components(
        as_double,
      )
      state.full_year = Some(year)
      state.century = None
      state.short_year = None
      state.month = month
      state.day = day
      state.hour_value = hour
      state.hour_is_12 = false
      state.minute = minute
      state.second = second
      state.day_of_week = Some(wday)
      state.day_of_year = Some(yday)
      state.year_specified = true
      state.yday_derives_date = false
    }
  }
}

///|
fn strptime_directive(
  runtime : RuntimeContext,
  state : StrptimeState,
  input : String,
  pos : Int32,
  directive : Char,
) -> Int32? raise EvalError {
  match directive {
    '%' => strptime_match_literal(input, pos, '%')
    'n' | 't' => Some(skip_strptime_ws(input, pos))
    'F' => strptime_parse_format(runtime, state, input, pos, "%Y-%m-%d")
    'T' | 'X' => strptime_parse_format(runtime, state, input, pos, "%H:%M:%S")
    'R' => strptime_parse_format(runtime, state, input, pos, "%H:%M")
    'D' | 'x' => strptime_parse_format(runtime, state, input, pos, "%m/%d/%y")
    'r' => strptime_parse_format(runtime, state, input, pos, "%I:%M:%S %p")
    'c' =>
      strptime_parse_format(runtime, state, input, pos, "%a %b %e %H:%M:%S %Y")
    'Y' => {
      let (value, next) = match strptime_parse_number(input, pos, 4) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 9999 {
        return None
      }
      state.full_year = Some(value.to_int64())
      state.year_specified = true
      Some(next)
    }
    'C' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 99 {
        return None
      }
      state.century = Some(value)
      state.year_specified = true
      Some(next)
    }
    'y' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 99 {
        return None
      }
      state.short_year = Some(value)
      state.year_specified = true
      Some(next)
    }
    'm' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value < 1 || value > 12 {
        return None
      }
      state.month = value
      Some(next)
    }
    'd' | 'e' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value < 1 || value > 31 {
        return None
      }
      state.day = value
      Some(next)
    }
    'H' | 'k' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 23 {
        return None
      }
      state.hour_value = value
      state.hour_is_12 = false
      Some(next)
    }
    'I' | 'l' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value < 1 || value > 12 {
        return None
      }
      state.hour_value = value
      state.hour_is_12 = true
      Some(next)
    }
    'M' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 59 {
        return None
      }
      state.minute = value
      Some(next)
    }
    'S' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 61 {
        return None
      }
      state.second = value.to_double()
      Some(next)
    }
    'j' => {
      let (value, next) = match strptime_parse_number(input, pos, 3) {
        Some(parsed) => parsed
        None => return None
      }
      if value < 1 || value > 366 {
        return None
      }
      state.day_of_year = Some(value - 1)
      state.yday_derives_date = true
      Some(next)
    }
    'u' => {
      let (value, next) = match strptime_parse_number(input, pos, 1) {
        Some(parsed) => parsed
        None => return None
      }
      if value < 1 || value > 7 {
        return None
      }
      state.day_of_week = Some(value % 7)
      Some(next)
    }
    'w' => {
      let (value, next) = match strptime_parse_number(input, pos, 1) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 6 {
        return None
      }
      state.day_of_week = Some(value)
      Some(next)
    }
    'U' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 53 {
        return None
      }
      state.week_u = Some(value)
      Some(next)
    }
    'W' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 53 {
        return None
      }
      state.week_w = Some(value)
      Some(next)
    }
    'V' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 53 {
        return None
      }
      Some(next)
    }
    'G' => {
      let (value, next) = match strptime_parse_number(input, pos, 4) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 9999 {
        return None
      }
      Some(next)
    }
    'g' => {
      let (value, next) = match strptime_parse_number(input, pos, 2) {
        Some(parsed) => parsed
        None => return None
      }
      if value > 99 {
        return None
      }
      Some(next)
    }
    'a' | 'A' =>
      match
        strptime_match_name(
          input, pos, strptime_weekday_full_names, strptime_weekday_abbr_names,
        ) {
        Some((index, next)) => {
          state.day_of_week = Some(index)
          Some(next)
        }
        None => None
      }
    'b' | 'B' | 'h' =>
      match
        strptime_match_name(
          input, pos, strptime_month_full_names, strptime_month_abbr_names,
        ) {
        Some((index, next)) => {
          state.month = index + 1
          Some(next)
        }
        None => None
      }
    'p' =>
      if ascii_case_insensitive_match_at(input, pos, "am") {
        state.am_pm = Some(0)
        Some(pos + 2)
      } else if ascii_case_insensitive_match_at(input, pos, "pm") {
        state.am_pm = Some(1)
        Some(pos + 2)
      } else {
        None
      }
    'z' => strptime_parse_z(input, pos)
    'Z' => Some(strptime_parse_zone_name(input, pos))
    's' => {
      let (seconds, next) = match strptime_parse_epoch_seconds(input, pos) {
        Some(parsed) => parsed
        None => return None
      }
      strptime_apply_epoch(state, runtime, seconds)
      Some(next)
    }
    _ => None
  }
}

///|
fn strptime_parse_format(
  runtime : RuntimeContext,
  state : StrptimeState,
  input : String,
  start : Int32,
  format : String,
) -> Int32? raise EvalError {
  let mut pos = start
  let mut i = 0
  while i < format.length() {
    let ch = format.unsafe_get(i).to_int().unsafe_to_char()
    if ch != '%' {
      pos = match strptime_match_literal(input, pos, ch) {
        Some(next) => next
        None => return None
      }
      i += 1
      continue
    }
    if i + 1 >= format.length() {
      return None
    }
    let mut token_index = i + 1
    let first = format.unsafe_get(token_index).to_int().unsafe_to_char()
    let mut modifier = '\u{0000}'
    if first == 'E' || first == 'O' {
      modifier = first
      if token_index + 1 >= format.length() {
        return None
      }
      token_index += 1
    }
    let directive = format.unsafe_get(token_index).to_int().unsafe_to_char()
    if modifier == 'E' {
      if directive != 'c' &&
        directive != 'C' &&
        directive != 'x' &&
        directive != 'X' &&
        directive != 'Y' {
        return None
      }
    } else if modifier == 'O' {
      if directive != 'd' &&
        directive != 'e' &&
        directive != 'H' &&
        directive != 'I' &&
        directive != 'm' &&
        directive != 'M' &&
        directive != 'S' &&
        directive != 'u' &&
        directive != 'U' &&
        directive != 'V' &&
        directive != 'w' &&
        directive != 'W' &&
        directive != 'y' {
        return None
      }
    }
    pos = match strptime_directive(runtime, state, input, pos, directive) {
      Some(next) => next
      None => return None
    }
    i = token_index + 1
  }
  Some(pos)
}

///|
fn strptime_datetime_components(
  runtime : RuntimeContext,
  input : String,
  pattern : String,
) -> ParsedDateTime? raise EvalError {
  // Upstream #3679 starts from January 1, 1900, including for time-only formats.
  if input.contains("\u{0000}") || pattern.contains("\u{0000}") {
    raise TypeError("strptime/1 cannot handle strings containing NUL")
  }
  let state = strptime_state_new()
  let pos = match strptime_parse_format(runtime, state, input, 0, pattern) {
    Some(next) => next
    None => return None
  }
  if pos < input.length() &&
    !is_ascii_whitespace_char(input.unsafe_get(pos).to_int().unsafe_to_char()) {
    return None
  }
  let full_year = match state.full_year {
    Some(value) => value
    None =>
      (match (state.century, state.short_year) {
        (Some(century), Some(short)) => century * 100 + short
        (Some(century), None) => century * 100
        (None, Some(short)) =>
          if short >= 69 {
            1900 + short
          } else {
            2000 + short
          }
        (None, None) => 1900
      }).to_int64()
  }
  let year = (full_year % 400L).to_int() + 2000
  let mut month = state.month
  let mut day = state.day
  let mut day_of_year = state.day_of_year
  if state.yday_derives_date && state.year_specified {
    match state.day_of_year {
      Some(yday) => {
        let (derived_month, derived_day) = month_day_from_yday(year, yday)
        month = derived_month
        day = derived_day
      }
      None => ()
    }
  }
  if !state.yday_derives_date && day_of_year is None && state.year_specified {
    match state.day_of_week {
      Some(wday) => {
        let jan1_wday = positive_mod_int(days_from_civil(year, 1, 1) + 4, 7)
        let computed_yday = match state.week_u {
          Some(week) => Some(week * 7 + positive_mod_int(wday, 7) - jan1_wday)
          None =>
            match state.week_w {
              Some(week) => {
                let monday_based = positive_mod_int(wday + 6, 7)
                let jan1_monday = positive_mod_int(jan1_wday + 6, 7)
                Some(week * 7 + monday_based - jan1_monday)
              }
              None => None
            }
        }
        match computed_yday {
          Some(yday) if yday >= 0 && yday < days_in_month(year, 12) + 334 => {
            let (derived_month, derived_day) = month_day_from_yday(year, yday)
            month = derived_month
            day = derived_day
            day_of_year = Some(yday)
          }
          _ => ()
        }
      }
      None => ()
    }
  }
  let hour = if state.hour_is_12 {
    let base = if state.hour_value == 12 { 0 } else { state.hour_value }
    let add = if state.am_pm == Some(1) { 12 } else { 0 }
    base + add
  } else {
    state.hour_value
  }
  if month < 1 || month > 12 || day < 1 || day > 32 {
    return None
  }
  if hour < 0 || hour > 23 || state.minute < 0 || state.minute > 59 {
    return None
  }
  if state.second < 0.0 || state.second > 61.0 {
    return None
  }
  let day_of_week = match state.day_of_week {
    Some(value) => value
    None => positive_mod_int(days_from_civil(year, month, day) + 4, 7)
  }
  let day_of_year = match day_of_year {
    Some(value) => value
    None => day_of_year_from_date(year, month, day)
  }
  let suffix = if pos < input.length() {
    Some(input.exact_view(start=pos).to_owned())
  } else {
    None
  }
  Some({
    year: full_year,
    month,
    day,
    hour,
    minute: state.minute,
    second: state.second,
    day_of_week,
    day_of_year,
    suffix,
  })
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
            dt.year.to_int64(),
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
fn host_local_offset_seconds(
  runtime : RuntimeContext,
  reference : Int64,
) -> Int32 {
  match runtime.host.local_datetime_for(reference.to_double()) {
    Some(dt) => {
      let local_as_utc = datetime_components_to_epoch_seconds(
          dt.year.to_int64(),
          dt.month,
          dt.day,
          dt.hour,
          dt.minute,
          dt.second.floor(),
        )
        .floor()
        .to_int64()
      (local_as_utc - reference).to_int()
    }
    None => 0
  }
}

///|
fn host_local_zone_name(runtime : RuntimeContext, reference : Int64) -> String {
  match runtime.host.local_datetime_for(reference.to_double()) {
    Some(dt) => if dt.zone_name == "" { "GMT" } else { dt.zone_name }
    None => "GMT"
  }
}

///|
fn make_utc_strftime_context(
  runtime : RuntimeContext,
  input : Value,
  fn_name : String,
) -> StrftimeContext raise EvalError {
  let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_format_components(
    input, fn_name,
  )
  let utc_seconds = datetime_components_to_epoch_seconds(
      year,
      month,
      day,
      hour,
      minute,
      second.floor(),
    )
    .floor()
    .to_int64()
  let reference = match input {
    Number(seconds, _) => seconds.floor().to_int64()
    _ => utc_seconds
  }
  let local_offset = host_local_offset_seconds(runtime, reference)
  {
    year,
    month,
    day,
    hour,
    minute,
    second,
    day_of_week,
    day_of_year,
    utc_offset_seconds: 0,
    zone_name: "GMT",
    epoch_seconds: utc_seconds - local_offset.to_int64(),
  }
}

///|
fn make_local_strftime_context(
  runtime : RuntimeContext,
  input : Value,
  fn_name : String,
) -> StrftimeContext raise EvalError {
  match input {
    Number(seconds, _) =>
      match runtime.host.local_datetime_for(seconds) {
        Some(dt) => {
          let local_as_utc = datetime_components_to_epoch_seconds(
              dt.year.to_int64(),
              dt.month,
              dt.day,
              dt.hour,
              dt.minute,
              dt.second.floor(),
            )
            .floor()
            .to_int64()
          let reference = seconds.floor().to_int64()
          let offset = (local_as_utc - reference).to_int()
          {
            year: dt.year.to_int64(),
            month: dt.month,
            day: dt.day,
            hour: dt.hour,
            minute: dt.minute,
            second: dt.second,
            day_of_week: dt.day_of_week,
            day_of_year: dt.day_of_year,
            utc_offset_seconds: offset,
            zone_name: if dt.zone_name == "" {
              "GMT"
            } else {
              dt.zone_name
            },
            epoch_seconds: reference,
          }
        }
        None => {
          let (year, month, day, hour, minute, second, day_of_week, day_of_year) = epoch_seconds_to_datetime_components(
            seconds,
          )
          let utc_seconds = datetime_components_to_epoch_seconds(
              year,
              month,
              day,
              hour,
              minute,
              second.floor(),
            )
            .floor()
            .to_int64()
          {
            year,
            month,
            day,
            hour,
            minute,
            second,
            day_of_week,
            day_of_year,
            utc_offset_seconds: 0,
            zone_name: "GMT",
            epoch_seconds: utc_seconds,
          }
        }
      }
    _ => {
      let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_format_components(
        input, fn_name,
      )
      let utc_seconds = datetime_components_to_epoch_seconds(
          year,
          month,
          day,
          hour,
          minute,
          second.floor(),
        )
        .floor()
        .to_int64()
      let offset = host_local_offset_seconds(runtime, utc_seconds)
      let zone = host_local_zone_name(runtime, utc_seconds)
      {
        year,
        month,
        day,
        hour,
        minute,
        second,
        day_of_week,
        day_of_year,
        utc_offset_seconds: offset,
        zone_name: zone,
        epoch_seconds: utc_seconds - offset.to_int64(),
      }
    }
  }
}

///|
fn make_plain_strftime_context(
  input : Value,
  fn_name : String,
) -> StrftimeContext raise EvalError {
  let (year, month, day, hour, minute, second, day_of_week, day_of_year) = datetime_input_to_format_components(
    input, fn_name,
  )
  let utc_seconds = datetime_components_to_epoch_seconds(
      year,
      month,
      day,
      hour,
      minute,
      second.floor(),
    )
    .floor()
    .to_int64()
  {
    year,
    month,
    day,
    hour,
    minute,
    second,
    day_of_week,
    day_of_year,
    utc_offset_seconds: 0,
    zone_name: "GMT",
    epoch_seconds: utc_seconds,
  }
}

///|
fn todate_iso8601_json(input : Value) -> Value raise EvalError {
  let ctx = make_plain_strftime_context(input, "strftime/1")
  let sign = if ctx.year < 0L {
    "-"
  } else if ctx.year > 9999L {
    "+"
  } else {
    ""
  }
  let width = if sign == "" { 4 } else { 6 }
  let mut digits = ctx.year.abs().to_string()
  while digits.length() < width {
    digits = "0" + digits
  }
  Value::string(
    sign +
    digits +
    format_datetime_with_strftime_pattern("-%m-%dT%H:%M:%SZ", "strftime/1", ctx),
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
        let ctx = make_utc_strftime_context(runtime, input, "strftime/1")
        let out = []
        for format_value in formats {
          match format_value {
            String(pattern) => {
              let formatted = format_datetime_with_strftime_pattern(
                pattern, "strftime/1", ctx,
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
        let ctx = make_local_strftime_context(runtime, input, "strflocaltime/1")
        let out = []
        for format_value in formats {
          match format_value {
            String(pattern) => {
              let formatted = format_datetime_with_strftime_pattern(
                pattern, "strflocaltime/1", ctx,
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
              match strptime_datetime_components(runtime, input_text, pattern) {
                Some(parsed) => {
                  let values = match
                    datetime_components_to_json_array(
                      parsed.year,
                      parsed.month,
                      parsed.day,
                      parsed.hour,
                      parsed.minute,
                      parsed.second,
                      parsed.day_of_week,
                      parsed.day_of_year,
                    ) {
                    Array(a) => a
                    _ => []
                  }
                  let values = match parsed.suffix {
                    Some(suffix) => {
                      let appended = values.copy()
                      appended.push(Value::string(suffix))
                      appended
                    }
                    None => values
                  }
                  out.push(Value::array(values))
                }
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
