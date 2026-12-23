# jq Compatibility Diff Ledger

- maintained cases: `scripts/jq_compat_cases.json`
- upstream cases: `scripts/jq_compat_cases.upstream.json`
- upstream diff snapshot: `scripts/jq_upstream_failures.snapshot.json`
- upstream commit (HEAD): `9ec630989563aa53c5f9f3af31f82c07cba7b926`
- upstream commit (current): `9ec630989563aa53c5f9f3af31f82c07cba7b926`

## Corpus Status

| Corpus | Total | Passing | Declared Temporary Exceptions | Broken | Stale Exception Metadata |
| --- | ---: | ---: | ---: | ---: | ---: |
| maintained | 271 | 266 | 5 | 0 | 0 |
| upstream | 998 | 948 | 50 | 0 | 0 |

## Temporary Exceptions

- [maintained; all platforms] cli-earlier-error-division (`jq-1.8.2-earlier-input-error`): jq 1.8.2 replaces an earlier error status with the last input status; jqx retains 5 as required by upstream tests/shtest (#3753); remove when latest jq release retains exit status 5 after later inputs while matching stdout and stderr.
- [maintained; all platforms] cli-earlier-error-empty (`jq-1.8.2-earlier-input-error`): jq 1.8.2 replaces an earlier error status with the last input status; jqx retains 5 as required by upstream tests/shtest (#3753); remove when latest jq release retains exit status 5 after later inputs while matching stdout and stderr.
- [maintained; all platforms] cli-earlier-error-null (`jq-1.8.2-earlier-input-error`): jq 1.8.2 replaces an earlier error status with the last input status; jqx retains 5 as required by upstream tests/shtest (#3753); remove when latest jq release retains exit status 5 after later inputs while matching stdout and stderr.
- [maintained; all platforms] cli-earlier-error-raw-nul (`jq-1.8.2-earlier-input-error`): jq 1.8.2 replaces an earlier error status with the last input status; jqx retains 5 as required by upstream tests/shtest (#3753); remove when latest jq release retains exit status 5 after later inputs while matching stdout and stderr.
- [maintained; all platforms] cli-earlier-error-success (`jq-1.8.2-earlier-input-error`): jq 1.8.2 replaces an earlier error status with the last input status; jqx retains 5 as required by upstream tests/shtest (#3753); remove when latest jq release retains exit status 5 after later inputs while matching stdout and stderr.
- [upstream; all platforms] upstream-base64-test-l50 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l54 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l58 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l62 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l67 (`jq-1.8.2-base64-padding`): jq 1.8.2 decodes only the first padded segment of separately encoded interpolations; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-jq-test-l1122 (`jq-1.8.2-destructuring-break`): jq 1.8.2 catches break inside destructuring alternatives and retries the next pattern; jqx propagates break and returns only the first pattern as required by the vendored fixture and upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795 (#3592); remove when latest jq release propagates break through destructuring alternatives and matches this fixture, incorporating upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795.
- [upstream; all platforms] upstream-jq-test-l1126 (`jq-1.8.2-destructuring-break`): jq 1.8.2 catches break inside destructuring alternatives and retries the next pattern; jqx propagates break and returns only the first pattern as required by the vendored fixture and upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795 (#3592); remove when latest jq release propagates break through destructuring alternatives and matches this fixture, incorporating upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795.
- [upstream; all platforms] upstream-jq-test-l1209 (`jq-1.8.2-destructuring-path-expressions`): jq 1.8.2 rejects destructuring inside path expressions as an invalid path expression; jqx tracks the destructured path as required by the vendored fixture and upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9 (#3602); remove when latest jq release tracks destructuring in path expressions and matches this fixture, incorporating upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9.
- [upstream; all platforms] upstream-jq-test-l1213 (`jq-1.8.2-destructuring-path-expressions`): jq 1.8.2 rejects destructuring inside path expressions as an invalid path expression; jqx tracks the destructured path as required by the vendored fixture and upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9 (#3602); remove when latest jq release tracks destructuring in path expressions and matches this fixture, incorporating upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9.
- [upstream; all platforms] upstream-jq-test-l1217 (`jq-1.8.2-destructuring-path-expressions`): jq 1.8.2 rejects destructuring inside path expressions as an invalid path expression; jqx tracks the destructured path as required by the vendored fixture and upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9 (#3602); remove when latest jq release tracks destructuring in path expressions and matches this fixture, incorporating upstream fix 9cf96d593e76384fc9a25b52ca10290807186cb9.
- [upstream; all platforms] upstream-jq-test-l1268 (`jq-1.8.2-del-stable-indices`): jq 1.8.2 deletes overlapping paths using shifted array indices; jqx follows the vendored upstream fixture; remove when latest jq release uses original array indices for overlapping deletions (#3786) and matches the fixture.
- [upstream; all platforms] upstream-jq-test-l1277 (`jq-1.8.2-del-stable-indices`): jq 1.8.2 deletes overlapping paths using shifted array indices; jqx follows the vendored upstream fixture; remove when latest jq release uses original array indices for overlapping deletions (#3786) and matches the fixture.
- [upstream; all platforms] upstream-jq-test-l1281 (`jq-1.8.2-del-stable-indices`): jq 1.8.2 deletes overlapping paths using shifted array indices; jqx follows the vendored upstream fixture; remove when latest jq release uses original array indices for overlapping deletions (#3786) and matches the fixture.
- [upstream; all platforms] upstream-jq-test-l1585 (`jq-1.8.2-error-fallback-operator`): jq 1.8.2 rejects the ?// token; jqx accepts it and returns the vendored upstream fixture's expected value 1; remove when latest jq release accepts error(0) ?// 1 and returns 1.
- [upstream; all platforms] upstream-jq-test-l1994 (`jq-1.8.2-ascii-case-errors`): jq 1.8.2 reports explode input must be a string; jqx preserves the function-specific errors required by upstream commit 864d769d888e49621849c8ad616d794f099e713f (#3689) and the vendored fixture, covered by execute ascii case conversion tests; remove when latest jq release reports ascii_downcase and ascii_upcase input must be a string for this fixture, incorporating upstream commit 864d769d888e49621849c8ad616d794f099e713f.
- [upstream; win32] upstream-jq-test-l2018 (`jq-1.8.2-windows-strftime-encoding`): jq 1.8.2 for Windows emits non-UTF-8 mojibake for localized strftime names in this release artifact; jqx emits UTF-8 English names; remove when jq Windows release artifacts emit stable UTF-8 strftime names or jqx intentionally adopts platform-locale encoded output.
- [upstream; darwin] upstream-jq-test-l2039 (`jq-1.8.2-macos-invalid-timestamps`): jq 1.8.2 converts invalid timestamps to time_t before checking the range, which is undefined behavior; its macOS release returns false for this fixture, while jqx returns true as required by upstream fix a5dc7f59671e3330fd1fd0e5b3c2d155bde6a1a9 (#3645); remove when latest jq macOS release returns true for this fixture after incorporating upstream fix a5dc7f59671e3330fd1fd0e5b3c2d155bde6a1a9.
- [upstream; all platforms] upstream-jq-test-l2048 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 truncates rather than floors negative fractional timestamps; jqx returns [1969,11,31,23,59,59.5] as required by the vendored fixture and upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634); remove when latest jq release returns [1969,11,31,23,59,59.5] for this fixture, incorporating upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315.
- [upstream; all platforms] upstream-jq-test-l2067 (`jq-1.8.2-mktime-field-carry`): jq 1.8.2 clamps broken-down time fields to int instead of carrying them into larger fields; jqx carries seconds, minutes, hours, days, and months as required by the vendored fixture and upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81 (#3733); remove when latest jq release carries broken-down time fields and matches this fixture, incorporating upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81.
- [upstream; all platforms] upstream-jq-test-l2071 (`jq-1.8.2-mktime-field-carry`): jq 1.8.2 clamps broken-down time fields to int instead of carrying them into larger fields; jqx carries seconds, minutes, hours, days, and months as required by the vendored fixture and upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81 (#3733); remove when latest jq release carries broken-down time fields and matches this fixture, incorporating upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81.
- [upstream; all platforms] upstream-jq-test-l2076 (`jq-1.8.2-mktime-field-carry`): jq 1.8.2 clamps broken-down time fields to int instead of carrying them into larger fields; jqx carries seconds, minutes, hours, days, and months as required by the vendored fixture and upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81 (#3733); remove when latest jq release carries broken-down time fields and matches this fixture, incorporating upstream fix d8b9f14c437d9bb8271e5f60fdacf00344d35e81.
- [upstream; all platforms] upstream-jq-test-l2093 (`jq-1.8.2-strftime-result-too-long`): jq 1.8.2 reports unknown system failure for an oversized format; jqx reports the vendored upstream fixture's expected strftime/1: result too long; remove when latest jq release reports strftime/1: result too long for this fixture.
- [upstream; all platforms] upstream-jq-test-l2101 (`jq-1.8.2-strftime-result-too-long`): jq 1.8.2 reports unknown system failure for an oversized local format; jqx reports the vendored upstream fixture's expected strflocaltime/1: result too long; remove when latest jq release reports strflocaltime/1: result too long for this fixture.
- [upstream; all platforms] upstream-jq-test-l2110 (`jq-1.8.2-strptime-default-day`): jq 1.8.2 defaults a missing day to zero and converts to the previous month; jqx defaults to day one as required by upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847 (#3679) and the vendored fixture, covered by builtin_numeric tests; remove when latest jq release defaults a missing day to one and returns June 1 and January 1 for this fixture, incorporating upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847.
- [upstream; all platforms] upstream-jq-test-l2114 (`jq-1.8.2-strptime-default-day`): jq 1.8.2 leaves day zero and invalid weekday/year-day placeholders for a time-only format; jqx returns [1900,0,1,10,15,0,1,0] as required by upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847 (#3679) and the vendored fixture, covered by builtin_numeric tests; remove when latest jq release returns [1900,0,1,10,15,0,1,0] for this fixture, incorporating upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847.
- [upstream; all platforms] upstream-jq-test-l2118 (`jq-1.8.2-mktime-pre-epoch`): jq 1.8.2 reports mktime not supported on this platform for timestamp -2 and invalid gmtime representation for -1; jqx round-trips both timestamps as required by upstream fix 5c001b18d7237cce1fdba63608732163f978dd23 (#3671); remove when latest jq release round-trips this fixture to [-3,-2,-1,0,1], incorporating upstream fix 5c001b18d7237cce1fdba63608732163f978dd23.
- [upstream; all platforms] upstream-jq-test-l2122 (`jq-1.8.2-mktime-pre-epoch`): jq 1.8.2 reports invalid gmtime representation when the normalized timestamp is -1; jqx returns -1 as required by upstream fix 5c001b18d7237cce1fdba63608732163f978dd23 (#3671); remove when latest jq release normalizes day zero in this fixture and returns -1, incorporating upstream fix 5c001b18d7237cce1fdba63608732163f978dd23.
- [upstream; all platforms] upstream-jq-test-l2225 (`jq-1.8.2-fromdateiso8601-surrounding-whitespace`): jq 1.8.2 accepts surrounding whitespace; jqx rejects both forms as required by the vendored upstream fixture; remove when latest jq release rejects both surrounding-whitespace inputs and this fixture returns ["ERR","ERR"].
- [upstream; all platforms] upstream-jq-test-l2608 (`jq-1.8.2-negate-zero-sign`): jq 1.8.2 loses the sign when negating a decnum literal; jqx preserves the sign as required by upstream commit afa23a53cde43cbd7d6e5d91ae759e342d518de6 (#3662) and the vendored fixture, covered by execute unary negation keeps the sign of zero; remove when latest jq release returns ["-0","0","-0","0"] for this fixture, incorporating upstream commit afa23a53cde43cbd7d6e5d91ae759e342d518de6.
- [upstream; all platforms] upstream-jq-test-l2626 (`jq-1.8.2-double-rounding`): jq 1.8.2 rounds long decimal literals twice when converting to double; jqx rounds all digits once as required by the vendored fixture and upstream fix 0777ba33fc206f05967851b2231e6c4091e07a76 (#3695); remove when latest jq release converts these long literals to the fixture's nearest doubles, incorporating upstream fix 0777ba33fc206f05967851b2231e6c4091e07a76.
- [upstream; all platforms] upstream-jq-test-l2922 (`jq-1.8.2-reduce-init-backtracking`): jq 1.8.2 loses reduce input when backtracking over multiple initializer outputs; jqx preserves input as required by the vendored fixture and upstream fix df24981307658868759faaea76b817cc62dd6be0 (#3633); remove when latest jq release preserves reduce input across initializer backtracking and matches this fixture, incorporating upstream fix df24981307658868759faaea76b817cc62dd6be0.
- [upstream; all platforms] upstream-jq-test-l2928 (`jq-1.8.2-reduce-init-backtracking`): jq 1.8.2 loses reduce input when backtracking over multiple initializer outputs; jqx returns 3 and 13 as required by the vendored fixture and upstream fix df24981307658868759faaea76b817cc62dd6be0 (#3633); remove when latest jq release preserves reduce input across initializer backtracking and returns 3 and 13 for this fixture, incorporating upstream fix df24981307658868759faaea76b817cc62dd6be0.
- [upstream; all platforms] upstream-jq-test-l2994 (`jq-1.8.2-delpaths-deep-comparison`): jq 1.8.2 can abort when comparing deeply nested path components; jqx follows the vendored upstream fixture; remove when latest jq release reports Comparison too deep for this fixture (#3681) and matches the fixture.
- [upstream; all platforms] upstream-jq-test-l507 (`jq-1.8.2-slice-extension-hidden-elements`): jq 1.8.2 exposes sliced-away array elements when extending a slice; jqx returns null padding as required by the vendored fixture and upstream fix 0563cba6a30c887a9dd383a72053d40a173bfc9d (#3601); remove when latest jq release pads extended slices with null instead of exposing hidden elements, incorporating upstream fix 0563cba6a30c887a9dd383a72053d40a173bfc9d.
- [upstream; all platforms] upstream-jq-test-l748 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-jq-test-l752 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-jq-test-l756 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-jq-test-l949 (`jq-1.8.2-function-param-shadowing`): jq 1.8.2 binds value parameters as both `$x` and `x`, so plain names resolve to the parameters; jqx binds only `$x` as required by the vendored fixture and upstream fix dcae71d001676c6eb27ed748198e7d4ad2174c83 (#3837); remove when latest jq release returns [1,0,2,3] for this fixture, incorporating upstream fix dcae71d001676c6eb27ed748198e7d4ad2174c83.
- [upstream; all platforms] upstream-jq-test-l954 (`jq-1.8.2-function-param-shadowing`): jq 1.8.2 binds value parameters as both `$x` and `x`, so `x` resolves to the parameter; jqx reports the unknown function required by the vendored fixture and upstream fix dcae71d001676c6eb27ed748198e7d4ad2174c83 (#3837); remove when latest jq release rejects this fixture and matches the vendored fixture error, incorporating upstream fix dcae71d001676c6eb27ed748198e7d4ad2174c83.
- [upstream; all platforms] upstream-onig-test-l10 (`jq-1.8.2-lookaround-captures`): jq 1.8.2 reports captures inside zero-width lookaround matches as empty; jqx reports the captured text as required by the vendored fixture and upstream commit bd646517b5e330ae81c80e07777cf3d451733972; remove when latest jq release reports lookaround captures and matches this fixture, incorporating upstream commit bd646517b5e330ae81c80e07777cf3d451733972.
- [upstream; all platforms] upstream-onig-test-l103 (`jq-1.8.2-counted-empty-capture`): jq 1.8.2 can abort on reversed capture bounds; upstream builtin.c (#3787) emits empty captures in offset,string,length,name order, while onig.test lists length before string; remove when latest jq release emits both empty captures in CLI order without aborting (#3787); remove the capture order override with this exception.
- [upstream; all platforms] upstream-onig-test-l112 (`jq-1.8.2-counted-empty-capture`): jq 1.8.2 can abort for a counted group whose capture starts past its end; jqx follows the vendored upstream fixture; remove when latest jq release treats reversed capture bounds as an empty capture (#3787) and matches the fixture.
- [upstream; all platforms] upstream-onig-test-l14 (`jq-1.8.2-lookaround-captures`): jq 1.8.2 reports captures inside zero-width lookaround matches as empty; jqx reports the captured text as required by the vendored fixture and upstream commit bd646517b5e330ae81c80e07777cf3d451733972; remove when latest jq release reports lookaround captures and matches this fixture, incorporating upstream commit bd646517b5e330ae81c80e07777cf3d451733972.
- [upstream; all platforms] upstream-onig-test-l18 (`jq-1.8.2-lookaround-captures`): jq 1.8.2 reports captures inside zero-width lookaround matches as empty; jqx reports the captured text as required by the vendored fixture and upstream commit bd646517b5e330ae81c80e07777cf3d451733972; remove when latest jq release reports lookaround captures and matches this fixture, incorporating upstream commit bd646517b5e330ae81c80e07777cf3d451733972.
- [upstream; all platforms] upstream-onig-test-l27 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-onig-test-l31 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-onig-test-l35 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-optional-test-l13 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 negative fractional gmtime results are not monotonic; jqx matches the sorted-date fixture added by upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634), with pre-epoch timestamps also unsupported by the Windows release artifact; remove when latest jq release artifact on the target platform produces monotonic gmtime results for the fixture; remove or re-scope the exception when the fractional fix lands but Windows remains unsupported.
- [upstream; win32] upstream-optional-test-l4 (`jq-1.8.2-windows-strftime-encoding`): jq 1.8.2 for Windows emits non-UTF-8 mojibake for localized strftime names in this release artifact; jqx emits UTF-8 English names; remove when jq Windows release artifacts emit stable UTF-8 strftime names or jqx intentionally adopts platform-locale encoded output.
- [upstream; all platforms] upstream-optional-test-l9 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 truncates rather than floors negative fractional timestamps; jqx matches upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634). Windows release artifacts additionally misreport pre-epoch weekdays, which the upstream fixture marks unsupported on mingw/WIN32; remove when latest jq release artifact on the target platform matches the fixture, including floored seconds and correct pre-epoch weekday; remove or re-scope the exception when the fractional fix lands but Windows remains unsupported.

## Broken Cases

- none

## Stale Exception Metadata

- none

## Upstream Drift Summary

- upstream cases old/new: 998 -> 998
- upstream cases added/removed/changed: 0 / 0 / 11
- upstream differences old/new: 47 -> 47
- upstream differences new/resolved/changed: 0 / 0 / 11

## New Upstream Differences

- none

## Resolved Upstream Differences

- none

## Upstream Difference Behavior Changes

- upstream-jq-test-l1209 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l1213 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l1217 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l2067 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l2071 (`runtime-error-vs-jq-success` -> `temporary-exception`)
- upstream-jq-test-l2076 (`runtime-error-vs-jq-success` -> `temporary-exception`)
- upstream-jq-test-l949 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l954 (`unknown-function` -> `temporary-exception`)
- upstream-onig-test-l10 (`output-mismatch` -> `temporary-exception`)
- upstream-onig-test-l14 (`output-mismatch` -> `temporary-exception`)
- upstream-onig-test-l18 (`output-mismatch` -> `temporary-exception`)

## Upstream Case Behavior Changes

- upstream-jq-test-l1209: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l1213: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l1217: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2067: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2071: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2076: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l949: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l954: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-onig-test-l10: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-onig-test-l14: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-onig-test-l18: compat_status, compat_ledger_id, compat_reason, compat_removal_condition

## Added Upstream Cases

- none

## Removed Upstream Cases

- none

