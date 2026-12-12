# jq Compatibility Diff Ledger

- maintained cases: `scripts/jq_compat_cases.json`
- upstream cases: `scripts/jq_compat_cases.upstream.json`
- upstream diff snapshot: `scripts/jq_upstream_failures.snapshot.json`
- upstream commit (HEAD): `77f38e14313305cfef2c3cb44cc4e7a159460112`
- upstream commit (current): `77f38e14313305cfef2c3cb44cc4e7a159460112`

## Corpus Status

| Corpus | Total | Passing | Declared Temporary Exceptions | Broken | Stale Exception Metadata |
| --- | ---: | ---: | ---: | ---: | ---: |
| maintained | 266 | 266 | 0 | 0 | 0 |
| upstream | 972 | 940 | 32 | 0 | 0 |

## Temporary Exceptions

- [upstream; all platforms] upstream-base64-test-l50 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l54 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l58 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l62 (`jq-1.8.2-base64-padding`): jq 1.8.2 stops decoding at the first padding character and ignores trailing data; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-base64-test-l67 (`jq-1.8.2-base64-padding`): jq 1.8.2 decodes only the first padded segment of separately encoded interpolations; jqx rejects data after padding as required by the vendored fixture and upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82 (#3732); remove when latest jq release rejects data after base64 padding and matches this fixture, incorporating upstream fix 3e208ae2b67e3963a6ca5eca99005556046fef82.
- [upstream; all platforms] upstream-jq-test-l1108 (`jq-1.8.2-destructuring-break`): jq 1.8.2 catches break inside destructuring alternatives and retries the next pattern; jqx propagates break and returns only the first pattern as required by the vendored fixture and upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795 (#3592); remove when latest jq release propagates break through destructuring alternatives and matches this fixture, incorporating upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795.
- [upstream; all platforms] upstream-jq-test-l1112 (`jq-1.8.2-destructuring-break`): jq 1.8.2 catches break inside destructuring alternatives and retries the next pattern; jqx propagates break and returns only the first pattern as required by the vendored fixture and upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795 (#3592); remove when latest jq release propagates break through destructuring alternatives and matches this fixture, incorporating upstream fix 6c8be16e2b84eab5fe7b33979fe7c497f2a0c795.
- [upstream; all platforms] upstream-jq-test-l1540 (`jq-1.8.2-error-fallback-operator`): jq 1.8.2 rejects the ?// token; jqx accepts it and returns the vendored upstream fixture's expected value 1; remove when latest jq release accepts error(0) ?// 1 and returns 1.
- [upstream; all platforms] upstream-jq-test-l1949 (`jq-1.8.2-ascii-case-errors`): jq 1.8.2 reports explode input must be a string; jqx preserves the function-specific errors required by upstream commit 864d769d888e49621849c8ad616d794f099e713f (#3689) and the vendored fixture, covered by execute ascii case conversion tests; remove when latest jq release reports ascii_downcase and ascii_upcase input must be a string for this fixture, incorporating upstream commit 864d769d888e49621849c8ad616d794f099e713f.
- [upstream; win32] upstream-jq-test-l1973 (`jq-1.8.2-windows-strftime-encoding`): jq 1.8.2 for Windows emits non-UTF-8 mojibake for localized strftime names in this release artifact; jqx emits UTF-8 English names; remove when jq Windows release artifacts emit stable UTF-8 strftime names or jqx intentionally adopts platform-locale encoded output.
- [upstream; all platforms] upstream-jq-test-l2003 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 truncates rather than floors negative fractional timestamps; jqx returns [1969,11,31,23,59,59.5] as required by the vendored fixture and upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634); remove when latest jq release returns [1969,11,31,23,59,59.5] for this fixture, incorporating upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315.
- [upstream; all platforms] upstream-jq-test-l2033 (`jq-1.8.2-strftime-result-too-long`): jq 1.8.2 reports unknown system failure for an oversized format; jqx reports the vendored upstream fixture's expected strftime/1: result too long; remove when latest jq release reports strftime/1: result too long for this fixture.
- [upstream; all platforms] upstream-jq-test-l2041 (`jq-1.8.2-strftime-result-too-long`): jq 1.8.2 reports unknown system failure for an oversized local format; jqx reports the vendored upstream fixture's expected strflocaltime/1: result too long; remove when latest jq release reports strflocaltime/1: result too long for this fixture.
- [upstream; all platforms] upstream-jq-test-l2050 (`jq-1.8.2-strptime-default-day`): jq 1.8.2 defaults a missing day to zero and converts to the previous month; jqx defaults to day one as required by upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847 (#3679) and the vendored fixture, covered by builtin_numeric tests; remove when latest jq release defaults a missing day to one and returns June 1 and January 1 for this fixture, incorporating upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847.
- [upstream; all platforms] upstream-jq-test-l2054 (`jq-1.8.2-strptime-default-day`): jq 1.8.2 leaves day zero and invalid weekday/year-day placeholders for a time-only format; jqx returns [1900,0,1,10,15,0,1,0] as required by upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847 (#3679) and the vendored fixture, covered by builtin_numeric tests; remove when latest jq release returns [1900,0,1,10,15,0,1,0] for this fixture, incorporating upstream commit ac35c7dcbb991fa0f3c3196dd00ca479211e9847.
- [upstream; all platforms] upstream-jq-test-l2058 (`jq-1.8.2-mktime-pre-epoch`): jq 1.8.2 reports mktime not supported on this platform for timestamp -2 and invalid gmtime representation for -1; jqx round-trips both timestamps as required by upstream fix 5c001b18d7237cce1fdba63608732163f978dd23 (#3671); remove when latest jq release round-trips this fixture to [-3,-2,-1,0,1], incorporating upstream fix 5c001b18d7237cce1fdba63608732163f978dd23.
- [upstream; all platforms] upstream-jq-test-l2062 (`jq-1.8.2-mktime-pre-epoch`): jq 1.8.2 reports invalid gmtime representation when the normalized timestamp is -1; jqx returns -1 as required by upstream fix 5c001b18d7237cce1fdba63608732163f978dd23 (#3671); remove when latest jq release normalizes day zero in this fixture and returns -1, incorporating upstream fix 5c001b18d7237cce1fdba63608732163f978dd23.
- [upstream; all platforms] upstream-jq-test-l2165 (`jq-1.8.2-fromdateiso8601-surrounding-whitespace`): jq 1.8.2 accepts surrounding whitespace; jqx rejects both forms as required by the vendored upstream fixture; remove when latest jq release rejects both surrounding-whitespace inputs and this fixture returns ["ERR","ERR"].
- [upstream; all platforms] upstream-jq-test-l2540 (`jq-1.8.2-negate-zero-sign`): jq 1.8.2 loses the sign when negating a decnum literal; jqx preserves the sign as required by upstream commit afa23a53cde43cbd7d6e5d91ae759e342d518de6 (#3662) and the vendored fixture, covered by execute unary negation keeps the sign of zero; remove when latest jq release returns ["-0","0","-0","0"] for this fixture, incorporating upstream commit afa23a53cde43cbd7d6e5d91ae759e342d518de6.
- [upstream; all platforms] upstream-jq-test-l2558 (`jq-1.8.2-double-rounding`): jq 1.8.2 rounds long decimal literals twice when converting to double; jqx rounds all digits once as required by the vendored fixture and upstream fix 0777ba33fc206f05967851b2231e6c4091e07a76 (#3695); remove when latest jq release converts these long literals to the fixture's nearest doubles, incorporating upstream fix 0777ba33fc206f05967851b2231e6c4091e07a76.
- [upstream; all platforms] upstream-jq-test-l2854 (`jq-1.8.2-reduce-init-backtracking`): jq 1.8.2 loses reduce input when backtracking over multiple initializer outputs; jqx preserves input as required by the vendored fixture and upstream fix df24981307658868759faaea76b817cc62dd6be0 (#3633); remove when latest jq release preserves reduce input across initializer backtracking and matches this fixture, incorporating upstream fix df24981307658868759faaea76b817cc62dd6be0.
- [upstream; all platforms] upstream-jq-test-l2860 (`jq-1.8.2-reduce-init-backtracking`): jq 1.8.2 loses reduce input when backtracking over multiple initializer outputs; jqx returns 3 and 13 as required by the vendored fixture and upstream fix df24981307658868759faaea76b817cc62dd6be0 (#3633); remove when latest jq release preserves reduce input across initializer backtracking and returns 3 and 13 for this fixture, incorporating upstream fix df24981307658868759faaea76b817cc62dd6be0.
- [upstream; all platforms] upstream-jq-test-l507 (`jq-1.8.2-slice-extension-hidden-elements`): jq 1.8.2 exposes sliced-away array elements when extending a slice; jqx returns null padding as required by the vendored fixture and upstream fix 0563cba6a30c887a9dd383a72053d40a173bfc9d (#3601); remove when latest jq release pads extended slices with null instead of exposing hidden elements, incorporating upstream fix 0563cba6a30c887a9dd383a72053d40a173bfc9d.
- [upstream; all platforms] upstream-jq-test-l748 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-jq-test-l752 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-jq-test-l756 (`jq-1.8.2-finite-nan`): jq 1.8.2 treats NaN as finite; jqx excludes NaN from isfinite and finites as required by the vendored fixture and upstream fix bf1da844998ca8faedd262717102dbfc197a6903 (#3510); remove when latest jq release excludes NaN from isfinite and finites, incorporating upstream fix bf1da844998ca8faedd262717102dbfc197a6903.
- [upstream; all platforms] upstream-onig-test-l15 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-onig-test-l19 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-onig-test-l23 (`jq-onig-zero-width-multibyte-boundary`): jq's current release matches empty regex at byte boundaries inside multibyte characters; jqx implements the upstream fixture's intended char-boundary semantics (upstream comment: 'global zero-width matches must not land inside a multibyte character'); remove when jq release adopts char-boundary zero-width match semantics matching upstream fixture expectations.
- [upstream; all platforms] upstream-optional-test-l13 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 negative fractional gmtime results are not monotonic; jqx matches the sorted-date fixture added by upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634), with pre-epoch timestamps also unsupported by the Windows release artifact; remove when latest jq release artifact on the target platform produces monotonic gmtime results for the fixture; remove or re-scope the exception when the fractional fix lands but Windows remains unsupported.
- [upstream; win32] upstream-optional-test-l4 (`jq-1.8.2-windows-strftime-encoding`): jq 1.8.2 for Windows emits non-UTF-8 mojibake for localized strftime names in this release artifact; jqx emits UTF-8 English names; remove when jq Windows release artifacts emit stable UTF-8 strftime names or jqx intentionally adopts platform-locale encoded output.
- [upstream; all platforms] upstream-optional-test-l9 (`jq-1.8.2-negative-gmtime`): jq 1.8.2 truncates rather than floors negative fractional timestamps; jqx matches upstream fix 6aeafff056a988c20672ac1359b2beea13fb9315 (#3634). Windows release artifacts additionally misreport pre-epoch weekdays, which the upstream fixture marks unsupported on mingw/WIN32; remove when latest jq release artifact on the target platform matches the fixture, including floored seconds and correct pre-epoch weekday; remove or re-scope the exception when the fractional fix lands but Windows remains unsupported.

## Broken Cases

- none

## Stale Exception Metadata

- none

## Upstream Drift Summary

- upstream cases old/new: 972 -> 972
- upstream cases added/removed/changed: 0 / 0 / 14
- upstream differences old/new: 32 -> 32
- upstream differences new/resolved/changed: 2 / 2 / 18

## New Upstream Differences

- upstream-jq-test-l1973 (`temporary-exception`)
- upstream-optional-test-l4 (`temporary-exception`)

## Resolved Upstream Differences

- upstream-jq-test-l1994
- upstream-onig-test-l50

## Upstream Difference Behavior Changes

- upstream-base64-test-l50 (`output-mismatch` -> `temporary-exception`)
- upstream-base64-test-l54 (`output-mismatch` -> `temporary-exception`)
- upstream-base64-test-l58 (`output-mismatch` -> `temporary-exception`)
- upstream-base64-test-l62 (`output-mismatch` -> `temporary-exception`)
- upstream-base64-test-l67 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l1108 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l1112 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l2003 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l2050 (`temporary-exception` -> `temporary-exception`)
- upstream-jq-test-l2054 (`temporary-exception` -> `temporary-exception`)
- upstream-jq-test-l2165 (`temporary-exception` -> `temporary-exception`)
- upstream-jq-test-l2558 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l2860 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l507 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l748 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l752 (`output-mismatch` -> `temporary-exception`)
- upstream-jq-test-l756 (`unknown-function` -> `temporary-exception`)
- upstream-optional-test-l9 (`temporary-exception` -> `temporary-exception`)

## Upstream Case Behavior Changes

- upstream-base64-test-l50: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-base64-test-l54: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-base64-test-l58: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-base64-test-l62: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-base64-test-l67: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l1108: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l1112: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2003: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2558: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l2860: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l507: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l748: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l752: compat_status, compat_ledger_id, compat_reason, compat_removal_condition
- upstream-jq-test-l756: compat_status, compat_ledger_id, compat_reason, compat_removal_condition

## Added Upstream Cases

- none

## Removed Upstream Cases

- none

