///|
test "unicode property lookup sanity" {
  guard @regex_unicode.lookup_unicode_property("Word") is Some(_) else {
    fail("expected Word property")
  }
  guard @regex_unicode.lookup_posix_class("word") is Some(_) else {
    fail("expected word POSIX class")
  }
  guard @regex_unicode.lookup_unicode_property("L") is Some(_) else {
    fail("expected L property")
  }
  guard @regex_unicode.lookup_unicode_property("ASCII") is Some(_) else {
    fail("expected ASCII property")
  }
}
