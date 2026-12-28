///|
/// Shared execution budgets. jq 1.8.2 uses a 10,000-slot parse stack and a
/// 10,000-level print limit. The default call depth stays conservative for
/// embedded MoonBit and JS/TS hosts; the native CLI derives a larger budget
/// from its reserved thread stack.

///|
pub const DEFAULT_MAX_CALL_DEPTH : Int32 = 64

///|
/// Safety budget for trampolined tail calls. Tail calls do not consume the
/// recursive call-depth budget, so they get a separate cap far above jq's
/// practical recursion depths.
pub const DEFAULT_MAX_TAIL_CALL_STEPS : Int32 = 100000000

///|
pub const MAX_PARSE_DEPTH : Int32 = 10000

///|
pub const MAX_VALUE_DEPTH : Int32 = 10000

///|
pub const MAX_PATH_DEPTH : Int32 = 10000

///|
pub const MAX_PRINT_DEPTH : Int32 = 10000

///|
pub const MAX_FILTER_DEPTH : Int32 = 10000

///|
pub const MAX_STREAM_PATH_DEPTH : Int32 = 65536

///|
pub const MAX_ARRAY_EXPAND_INDEX : Int32 = 134217727

///|
pub const MAX_STRING_REPEAT_LENGTH : Int32 = 16777216

///|
pub const JSON_BUFFER_COMPACT_THRESHOLD : Int32 = 32768

///|
let int32_max : Int32 = 2147483647

///|
let int32_min : Int32 = -2147483647 - 1

///|
let int32_max_double : Double = 2147483647.0

///|
let int32_min_double : Double = -2147483648.0

///|
let max_regex_width : Int32 = int32_max

///|
let regex_compile_cache_limit : Int32 = 256

///|
let max_decimal_scale : Int64 = 10000L
