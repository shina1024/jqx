// Copyright 2026 International Digital Economy Academy
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

///|
fn hex2i(hex : StringView) -> Int32 {
  let mut value = 0
  for c in hex {
    value = value * 16
    match c {
      '0'..<='9' => value = value + (c.to_int() - '0'.to_int())
      'a'..<='f' => value = value + (c.to_int() - 'a'.to_int() + 10)
      'A'..<='F' => value = value + (c.to_int() - 'A'.to_int() + 10)
      _ => panic()
    }
  }
  value
}

///|
fn ignore_case(cs : RecharSet) -> RecharSet {
  @regex_unicode.unicode_case_fold_set(cs)
}

///|
fn literal_set(ctx : ParserContext, code : Int32) -> RecharSet {
  let set = RecharSet::char(code)
  if ctx.ignore_case {
    ignore_case(set)
  } else {
    set
  }
}

///|
fn posix_cset(name : String) -> RecharSet {
  match @regex_unicode.lookup_posix_class(name) {
    Some(cs) => cs
    None => panic()
  }
}

///|
let posix_cset_digit : RecharSet = posix_cset("digit")

///|
let posix_cset_space : RecharSet = posix_cset("space")

///|
let posix_cset_word : RecharSet = posix_cset("word")
