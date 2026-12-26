# @shina1024/jqx

Direct-use JS/TS runtime for `jqx`. Start with `run(filter, input)` from `@shina1024/jqx`, and add standalone schema adapters only when you want validator-backed input and output checks.

See the repository root README for the CLI and MoonBit quick starts. This package README owns the detailed JS/TS runtime and `@shina1024/jqx/bind` guidance.

## Install

```bash
pnpm add @shina1024/jqx
```

## Quick Start

`@shina1024/jqx` is the main end-user surface. It bundles the MoonBit runtime and runs synchronously.

```ts
import { isValidJson, parseJson, run } from "@shina1024/jqx";

const values = run(".users[].name", {
  users: [{ name: "alice" }, { name: "bob" }],
});
// { ok: true, value: ["alice", "bob"] }

const parsed = parseJson('{"users":[{"name":"alice"}]}');
// { ok: true, value: { users: [{ name: "alice" }] } }

const valid = isValidJson('{"users":[{"name":"alice"}]}');
// true
```

Use the value lane when native JS values are convenient. This lane only accepts values that stay representable as plain JS JSON values, so non-finite numbers such as `Infinity`, `-Infinity`, and `NaN` are rejected. Object keys in this lane follow ECMAScript enumeration rules, including ascending order for integer-like keys.

## Compatibility Lane

`runJsonText(...)` is the fidelity-sensitive lane when jq-style JSON text matters, including object input and update order:

```ts
import { runJsonText } from "@shina1024/jqx";

const compat = runJsonText(".", "9007199254740993");
// { ok: true, value: ["9007199254740993"] }
```

`parseJson(...)` and `isValidJson(...)` follow the same value-lane contract. For example, `parseJson("1e309")` returns `{ ok: false, error: { kind: "input_value", ... } }` even though the JSON text is syntactically valid, because the resulting JS value would be `Infinity`. Use `runJsonText(...)` when jq-compatible numeric fidelity matters.

## Streaming JSON Text Input

`runJsonTextStream(filter, input)` streams JSON text outputs as `JqxResult<string, JqxRuntimeError>` items. `input` can be a JSON text string or an `AsyncIterable<string>` of chunks. Chunk boundaries may split strings, numbers, or nested containers; multiple JSON documents are processed one by one.

```ts
import { runJsonTextStream } from "@shina1024/jqx";

async function* chunks() {
  yield '{"a":';
  yield "1}\n[2";
  yield "3]";
}

for await (const item of runJsonTextStream(".[]", chunks())) {
  if (item.ok) console.log(item.value); // "1", "23"
}
```

When the filter uses `input` or `inputs`, the session buffers input until the stream ends and then shares one pull cursor between the outer loop and the filter. `CompiledFilter` exposes the same lane as `compiled.value.runJsonTextStream(input)`.

## Compiled Reuse

```ts
import { compile } from "@shina1024/jqx";

const compiled = compile(".items[]");
if (compiled.ok) {
  const result = compiled.value.run({ items: [1, 2, 3] });
  const compat = compiled.value.runJsonText('{"items":[1,2,3]}');
}
```

Compiled filters are the explicit reuse path. They expose `.run(...)` for JSON values and `.runJsonText(...)` for the compatibility lane.

Compiled filters stay on the synchronous direct runtime. `@shina1024/jqx/bind` remains a JSON-text backend integration surface instead of implying a second compiled-filter transport.

## Secondary Root Exports

The root package also keeps a secondary query lane:

- `query(...)` and `queryJsonText(...)`
- typed DSL and AST helpers such as `field`, `pipe`, `select`, and `toAst`
- adapter-facing runtime objects: `runtime` and `queryRuntime`

Use those when you need typed query composition or adapter integration, but the normal on-ramp stays `run(filter, input)`.

### Query DSL

```ts
import { field, query } from "@shina1024/jqx";

const result = query(field("user"), { user: { name: "alice" } });
// { ok: true, value: [{ name: "alice" }] }
```

`query` accepts either a typed DSL `Query` or a plain `QueryAst`. `queryJsonText` is the compatibility-lane equivalent.

## Schema Adapters

Schema adapters are separate packages built on the stable `runtime` and `queryRuntime` contract exported by `@shina1024/jqx`. They do not depend on internal runtime details.

Install the runtime plus one adapter package and one validator library:

```bash
pnpm add @shina1024/jqx @shina1024/jqx-zod-adapter zod
pnpm add @shina1024/jqx @shina1024/jqx-yup-adapter yup
pnpm add @shina1024/jqx @shina1024/jqx-valibot-adapter valibot
```

The canonical adapter packages are:

- `@shina1024/jqx-zod-adapter`
- `@shina1024/jqx-yup-adapter`
- `@shina1024/jqx-valibot-adapter`

Example with the Zod adapter:

```ts
import { runtime } from "@shina1024/jqx";
import { createAdapter } from "@shina1024/jqx-zod-adapter";
import { z } from "zod";

const adapter = createAdapter(runtime);

const result = await adapter.filter({
  filter: ".users[].name",
  input: { users: [{ name: "alice" }, { name: "bob" }] },
  inputSchema: z.object({
    users: z.array(z.object({ name: z.string() })),
  }),
  outputSchema: z.string(),
});
```

Each adapter keeps the same top-level jqx error kinds:

- `input_validation`
- `runtime`
- `output_validation`

The top-level `message` comes from jqx, while `issues` stays native to the selected validator library.

## Binding API

Use `@shina1024/jqx/bind` only when you need to connect a custom backend, such as a remote worker, RPC service, or a separately managed MoonBit runtime.

```ts
import { bindRuntime } from "@shina1024/jqx/bind";

const jqx = bindRuntime({
  async runJsonText(filter, input) {
    return { ok: true as const, value: [input] };
  },
});

const result = await jqx.run(".", { x: 1 });
```

Backends implement `runJsonText(...)` and optionally `runQueryJsonText(...)` or streaming methods. `bindRuntime` and `bindQueryRuntime` lift that JSON-text backend contract into value-lane and streaming helpers; they do not add compiled-filter methods. `jqx.runJsonTextStream(filter, input)` accepts the same string or `AsyncIterable<string>` input. Backends can implement `runJsonTextPull(filter, input)` to consume async iterable input directly; otherwise the client buffers chunks into one string before calling the existing JSON-text lanes.

Use `bindQueryRuntime` when the backend also implements `runQueryJsonText`.

## Choosing a Surface

- Use `run(...)` when you have native JS values and want the shortest path.
- Use `runJsonText(...)` when jq-style JSON text fidelity matters.
- Use `compile(...)` when the same jq program will run repeatedly.
- Use `query(...)` or `queryJsonText(...)` when you are already composing filters through the typed query DSL.
- Use `bindRuntime` or `bindQueryRuntime` only when the real execution engine lives behind a custom JSON-text transport.

That separation keeps the direct runtime synchronous and easy to embed while still leaving a clear integration lane for backends that cannot expose the in-process MoonBit runtime directly.

## Error Handling Example

```ts
import { run, runtimeErrorToMessage } from "@shina1024/jqx";

const result = run(".foo", { foo: 1 });
if (!result.ok) {
  console.error(runtimeErrorToMessage(result.error));
}
```

## Package Entry Points

- `@shina1024/jqx`
  - canonical direct runtime: `run`, `runJsonText`, `compile`, `parseJson`, `isValidJson`
  - secondary query lane: `query`, `queryJsonText`, typed DSL and AST helpers
  - secondary integration helpers: `runtime`, `queryRuntime`
- `@shina1024/jqx/bind`
  - `bindRuntime`
  - `bindQueryRuntime`
  - binding-specific runtime and client types
- standalone adapter packages on the stable runtime contract
  - `@shina1024/jqx-zod-adapter`
  - `@shina1024/jqx-yup-adapter`
  - `@shina1024/jqx-valibot-adapter`

## Error Model

Runtime operations return `JqxRuntimeError`:

- `{ kind: "backend_runtime", message, details? }`
- `{ kind: "input_stringify", message }`
- `{ kind: "input_value", message, path }`
- `{ kind: "output_parse", message, index }`
- `{ kind: "output_value", message, index, path }`

Helpers:

- `runtimeErrorToMessage(error)`
- `isJqxRuntimeError(value)`
- `toJqxRuntimeError(value)`

## Scripts

```bash
pnpm build
pnpm format
pnpm format:check
pnpm lint
pnpm lint:typeaware
pnpm typecheck
pnpm test
```

`pnpm build` runs Vite+ `vp pack` after the MoonBit JS runtime build, bundling ESM and emitting declarations with Oxc. `pnpm typecheck` runs Vite+ type-aware Oxlint checks.
The workspace uses Vite+ as the TS package toolchain entrypoint, so package verification follows the checked-in Vite+ versions instead of package-local formatter, linter, bundler, and test-runner dependencies.
`pnpm test` and `pnpm typecheck` both build `dist/` first so the package-name smoke tests and declaration fixtures run against the shipped entrypoints instead of source-file shortcuts.

## Related Docs

- Root cross-surface overview: [`../../README.mbt.md`](../../README.mbt.md)
- Zod adapter: [`../zod-adapter/README.md`](../zod-adapter/README.md)
- Yup adapter: [`../yup-adapter/README.md`](../yup-adapter/README.md)
- Valibot adapter: [`../valibot-adapter/README.md`](../valibot-adapter/README.md)
