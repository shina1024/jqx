///|
/// A compiled jq filter. `Filter` is the parsed program; this type adds the
/// input analysis computed once at compile time so repeated runs (CLI input
/// values, JS streaming chunks, reused MoonBit/TS filters) do not re-walk the
/// AST to decide input routing.
struct CompiledFilter {
  filter : Filter
  mentions_input : Bool
  reads_input : Bool
}

///|
fn CompiledFilter::make(filter : Filter) -> CompiledFilter {
  {
    filter,
    mentions_input: filter_mentions_input(filter),
    reads_input: filter_reads_input(filter),
  }
}

///|
/// Wraps a structurally constructed `Filter` (typed query DSL, tests) in the
/// compiled representation with the same analysis the parser path computes.
pub fn CompiledFilter::from_filter(filter : Filter) -> CompiledFilter {
  CompiledFilter::make(filter)
}

///|
pub fn CompiledFilter::filter(self : CompiledFilter) -> Filter {
  self.filter
}

///|
pub fn CompiledFilter::reads_input(self : CompiledFilter) -> Bool {
  self.reads_input
}

///|
pub impl Show for CompiledFilter with fn output(self, logger) {
  Show::output(self.filter, logger)
}
