///|
pub suberror RegexError {
  RegexError(at~ : Int32, hint~ : String)
}

///|
pub impl Show for RegexError with fn output(self, logger) {
  match self {
    RegexError(at~, hint~) => {
      logger.write_string("RegexError at position ")
      logger.write_object(at)
      logger.write_string(": ")
      logger.write_string(hint)
    }
  }
}

///|
pub enum AssertionKind {
  StartOfInput
  EndOfInput
  EndOfInputOrFinalNewline
  StartOfLine
  EndOfLine
  WordBoundary
  NotWordBoundary
  GraphemeBoundary
  NotGraphemeBoundary
  SearchStart
}

///|
pub enum QuantifierMode {
  Greedy
  NonGreedy
  Possessive
}

///|
pub struct Quantifier {
  min : Int32
  max : Int32?
  mode : QuantifierMode
}

///|
pub enum Node {
  Empty
  Fail
  Char(RecharSet)
  Literal(RecharSet, Bool)
  Sequence(ReadOnlyArray[Node])
  Alternation(ReadOnlyArray[Node])
  Quantifier(Quantifier, Node)
  Capture(Int32, String?, Node)
  Assertion(AssertionKind)
  GraphemeCluster
  BackrefNumber(Int32, String, Bool)
  BackrefLevel(ReadOnlyArray[Int32], Int32, Bool)
  Backref(ReadOnlyArray[Int32], Bool)
  Subroutine(Int32)
  SubroutineNumber(Int32, String)
  SubroutineName(String)
  ConditionalRef(ReadOnlyArray[Int32], Node, Node)
  ConditionalRefLevel(ReadOnlyArray[Int32], Int32, Node, Node)
  Conditional(Node, Node, Node)
  Absent(Node)
  AbsentExpr(Node, Node)
  AbsentStopper(Node)
  RangeClear
  Lookahead(Bool, Node)
  Lookbehind(Bool, Node)
  Atomic(Node)
  Keep
}
