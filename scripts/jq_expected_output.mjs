export function upstreamExpectedOutput(lines, emptyCaptureCliOrder = false) {
  const compact = lines
    .map((line) =>
      line.replace(/"(?:\\.|[^"\\])*"|[ \t\r\n]+/g, (token) =>
        token.startsWith('"') ? token : "",
      ),
    )
    .join("\n");
  if (!emptyCaptureCliOrder) return compact;
  // jq #3787 lists these keys in a different order in onig.test and builtin.c.
  // Require the exact CLI serialization, preserving all other tokens and order.
  const reordered = compact.replaceAll(
    /("captures":\[\{"offset":\d+,)"length":0,"string":"","name":null\}\]/g,
    '$1"string":"","length":0,"name":null}]',
  );
  if (reordered === compact) throw new Error("stale empty capture order override");
  return reordered;
}
