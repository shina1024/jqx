export function upstreamExpectedOutput(lines) {
  return lines
    .map((line) =>
      line.replace(/"(?:\\.|[^"\\])*"|[ \t\r\n]+/g, (token) =>
        token.startsWith('"') ? token : "",
      ),
    )
    .join("\n");
}
