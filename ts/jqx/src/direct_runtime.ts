import { moonbitRuntime } from "./moonbit_runtime.js";
import { exportQueryAstDocument, importQueryAstDocument } from "@shina1024/jqx-adapter-core";
import { parseRuntimeJsonText, decodeRuntimeOutputs } from "./runtime_json.js";
import { encodeRuntimeInput, inputValueError } from "./runtime_input.js";
import {
  normalizeRuntimeError,
  normalizeTypedDslQuery,
  type TypedDslQuery,
} from "./runtime_shared.js";

import type {
  InferJqOutput,
  Json,
  JqxQueryRuntime,
  JqxResult,
  JqxResultStream,
  JqxRuntime,
  JqxRuntimeError,
  QueryAst,
} from "@shina1024/jqx-adapter-core";

type DirectQueryInput = QueryAst | TypedDslQuery;
const compiledFilterRaw = new WeakMap<CompiledFilter, unknown>();

type TypedDslQueryOutput<Q extends TypedDslQuery> =
  Q extends TypedDslQuery<infer Output> ? Output : never;

type MoonBitRuntimeResult<T, E> = { _0: T } | { _0: E };

type MoonBitExports = {
  run_json_text(filter: string, input: string): MoonBitRuntimeResult<string[], unknown>;
  try_compile(filter: string): MoonBitRuntimeResult<unknown, unknown>;
  run_compiled_json_text(filter: unknown, input: string): MoonBitRuntimeResult<string[], unknown>;
  stream_new(filter: string): MoonBitRuntimeResult<unknown, unknown>;
  stream_new_compiled(filter: unknown): unknown;
  stream_feed(session: unknown, chunk: string): MoonBitRuntimeResult<string[], unknown>;
  stream_finish(session: unknown): MoonBitRuntimeResult<string[], unknown>;
  try_parse_json(input: string): MoonBitRuntimeResult<unknown, unknown>;
  is_valid_json(input: string): boolean;
  identity(): unknown;
  field(name: string): unknown;
  index(index: number): unknown;
  pipe(left: unknown, right: unknown): unknown;
  map(inner: unknown): unknown;
  literal(value: unknown): unknown;
  iter(): unknown;
  comma(left: unknown, right: unknown): unknown;
  call(name: string, args: unknown[]): unknown;
  select(predicate: unknown): unknown;
  eq(left: unknown, right: unknown): unknown;
  lt(left: unknown, right: unknown): unknown;
  gt(left: unknown, right: unknown): unknown;
  and_(left: unknown, right: unknown): unknown;
  or_(left: unknown, right: unknown): unknown;
  not_(value: unknown): unknown;
  add(left: unknown, right: unknown): unknown;
  if_else(cond: unknown, thenBranch: unknown, elseBranch: unknown): unknown;
  fallback(left: unknown, right: unknown): unknown;
  try_catch(inner: unknown, handler: unknown): unknown;
  query_json_text(query: unknown, input: string): MoonBitRuntimeResult<string[], unknown>;
};

function normalizeMoonBitModule(
  module: Record<string, unknown> & { default?: Record<string, unknown> },
): MoonBitExports {
  const normalized = ("run_json_text" in module ? module : module.default) as
    | MoonBitExports
    | undefined;
  if (normalized === undefined) {
    throw new TypeError("Failed to load MoonBit JS runtime");
  }
  return normalized;
}

const moonbit = normalizeMoonBitModule(moonbitRuntime);

function isMoonBitOk<T>(value: unknown): value is { _0: T } {
  return (
    typeof value === "object" &&
    value !== null &&
    "_0" in value &&
    typeof (value as { constructor?: { name?: unknown } }).constructor?.name === "string" &&
    (value as { constructor: { name: string } }).constructor.name.endsWith("Ok")
  );
}

function isMoonBitErr<E>(value: unknown): value is { _0: E } {
  return (
    typeof value === "object" &&
    value !== null &&
    "_0" in value &&
    typeof (value as { constructor?: { name?: unknown } }).constructor?.name === "string" &&
    (value as { constructor: { name: string } }).constructor.name.endsWith("Err")
  );
}

function fromMoonBitResult<T, U>(
  result: unknown,
  mapOk: (value: T) => U,
  context: string,
): JqxResult<U, JqxRuntimeError> {
  if (isMoonBitOk<T>(result)) {
    return { ok: true, value: mapOk(result._0) };
  }
  if (isMoonBitErr(result)) {
    return {
      ok: false,
      error: normalizeRuntimeError(result._0, `${context} failed`),
    };
  }
  return {
    ok: false,
    error: {
      kind: "backend_runtime",
      message: `${context} returned an unexpected result`,
    },
  };
}

function callMoonBit<T, U>(
  call: () => unknown,
  mapOk: (value: T) => U,
  context: string,
): JqxResult<U, JqxRuntimeError> {
  try {
    return fromMoonBitResult<T, U>(call(), mapOk, context);
  } catch (error) {
    return {
      ok: false,
      error: normalizeRuntimeError(error, `${context} failed`),
    };
  }
}

function toMoonBitValue(value: Json): unknown {
  const encoded = encodeRuntimeInput(value);
  if (!encoded.ok) {
    throw encoded.error;
  }
  const parsed = fromMoonBitResult<unknown, unknown>(
    moonbit.try_parse_json(encoded.value),
    (out) => out,
    "literal",
  );
  if (!parsed.ok) {
    throw parsed.error;
  }
  return parsed.value;
}

function compileDirectQueryAst(ast: QueryAst): unknown {
  switch (ast.kind) {
    case "identity":
      return moonbit.identity();
    case "field":
      return moonbit.field(ast.name);
    case "index":
      return moonbit.index(ast.index);
    case "pipe":
      return moonbit.pipe(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "map":
      return moonbit.map(compileDirectQueryAst(ast.inner));
    case "literal":
      return moonbit.literal(toMoonBitValue(ast.value));
    case "iter":
      return moonbit.iter();
    case "comma":
      return moonbit.comma(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "call":
      return moonbit.call(ast.name, ast.args.map(compileDirectQueryAst));
    case "select":
      return moonbit.select(compileDirectQueryAst(ast.predicate));
    case "eq":
      return moonbit.eq(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "lt":
      return moonbit.lt(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "gt":
      return moonbit.gt(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "and":
      return moonbit.and_(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "or":
      return moonbit.or_(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "not":
      return moonbit.not_(compileDirectQueryAst(ast.value));
    case "add":
      return moonbit.add(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "ifElse":
      return moonbit.if_else(
        compileDirectQueryAst(ast.cond),
        compileDirectQueryAst(ast.thenBranch),
        compileDirectQueryAst(ast.elseBranch),
      );
    case "fallback":
      return moonbit.fallback(compileDirectQueryAst(ast.left), compileDirectQueryAst(ast.right));
    case "tryCatch":
      return moonbit.try_catch(
        compileDirectQueryAst(ast.inner),
        compileDirectQueryAst(ast.handler),
      );
  }
}

function compileDirectQuery(query: DirectQueryInput): JqxResult<unknown, JqxRuntimeError> {
  try {
    const normalized = normalizeTypedDslQuery<QueryAst>(query);
    const snapshot = importQueryAstDocument(exportQueryAstDocument(normalized));
    if (!snapshot.ok) {
      if (
        snapshot.error.kind === "invalid_ast" &&
        snapshot.error.message === "Non-finite Json number"
      ) {
        return {
          ok: false,
          error: inputValueError(null),
        };
      }
      return {
        ok: false,
        error: { kind: "backend_runtime", message: snapshot.error.message },
      };
    }
    return { ok: true, value: compileDirectQueryAst(snapshot.value) };
  } catch (error) {
    return {
      ok: false,
      error: normalizeRuntimeError(error, "Failed to compile direct query"),
    };
  }
}

function runCompiledJsonTextInternal(
  filter: CompiledFilter,
  input: string,
): JqxResult<string[], JqxRuntimeError> {
  try {
    return fromMoonBitResult<string[], string[]>(
      moonbit.run_compiled_json_text(unwrapCompiledFilter(filter), input),
      (value) => value,
      "run_compiled_json_text",
    );
  } catch (error) {
    return {
      ok: false,
      error: normalizeRuntimeError(error, "run_compiled_json_text failed"),
    };
  }
}

function fromMoonBitStringStream(
  session: unknown,
  input: AsyncIterable<string>,
): JqxResultStream<string, JqxRuntimeError> {
  return (async function* () {
    try {
      for await (const chunk of input) {
        if (typeof chunk !== "string") {
          yield {
            ok: false,
            error: {
              kind: "backend_runtime",
              message: "Stream input must contain strings",
            },
          };
          return;
        }
        const fed = fromMoonBitResult<string[], string[]>(
          moonbit.stream_feed(session, chunk),
          (value) => value,
          "stream_feed",
        );
        if (!fed.ok) {
          yield fed;
          return;
        }
        for (const value of fed.value) {
          yield { ok: true, value };
        }
      }
      const finished = fromMoonBitResult<string[], string[]>(
        moonbit.stream_finish(session),
        (value) => value,
        "stream_finish",
      );
      if (!finished.ok) {
        yield finished;
        return;
      }
      for (const value of finished.value) {
        yield { ok: true, value };
      }
    } catch (error) {
      yield {
        ok: false,
        error: normalizeRuntimeError(error, "run_json_text_stream failed"),
      };
    }
  })();
}

function toAsyncChunks(
  input: string | AsyncIterable<string>,
): AsyncIterable<string> {
  if (typeof input === "string") {
    return (async function* () {
      yield input;
    })();
  }
  return input;
}

function runCompiledInternal(
  filter: CompiledFilter,
  input: Json,
): JqxResult<Json[], JqxRuntimeError> {
  const encoded = encodeRuntimeInput(input);
  if (!encoded.ok) {
    return encoded;
  }
  const runtimeOut = runCompiledJsonTextInternal(filter, encoded.value);
  if (!runtimeOut.ok) {
    return runtimeOut;
  }
  return decodeRuntimeOutputs(runtimeOut.value);
}

export class CompiledFilter<Filter extends string = string> {
  constructor(raw: unknown) {
    compiledFilterRaw.set(this, raw);
  }

  run<Input extends Json>(
    input: Input,
  ): JqxResult<InferJqOutput<Input, Filter, "json">[], JqxRuntimeError>;
  run(input: Json): JqxResult<Json[], JqxRuntimeError>;
  run(input: Json): JqxResult<Json[], JqxRuntimeError> {
    return runCompiledInternal(this, input);
  }

  runJsonText(input: string): JqxResult<string[], JqxRuntimeError> {
    return runCompiledJsonTextInternal(this, input);
  }

  runJsonTextStream(
    input: string | AsyncIterable<string>,
  ): JqxResultStream<string, JqxRuntimeError> {
    const raw = compiledFilterRaw.get(this);
    return (async function* () {
      let session: unknown;
      try {
        if (raw === undefined) {
          throw new TypeError("Invalid compiled filter");
        }
        session = moonbit.stream_new_compiled(raw);
      } catch (error) {
        yield {
          ok: false,
          error: normalizeRuntimeError(error, "stream_new_compiled failed"),
        };
        return;
      }
      yield* fromMoonBitStringStream(session, toAsyncChunks(input));
    })();
  }
}

function unwrapCompiledFilter(filter: CompiledFilter): unknown {
  const raw = compiledFilterRaw.get(filter);
  if (raw === undefined) {
    throw new TypeError("Invalid compiled filter");
  }
  return raw;
}

export interface JqxDirectRuntime extends JqxRuntime {
  runJsonText(filter: string, input: string): JqxResult<string[], JqxRuntimeError>;
  runJsonTextStream(
    filter: string,
    input: string | AsyncIterable<string>,
  ): JqxResultStream<string, JqxRuntimeError>;
  compile<Filter extends string>(
    filter: Filter,
  ): JqxResult<CompiledFilter<Filter>, JqxRuntimeError>;
  compile(filter: string): JqxResult<CompiledFilter, JqxRuntimeError>;
  parseJson(input: string): JqxResult<Json, JqxRuntimeError>;
  isValidJson(input: string): boolean;
}

export interface JqxDirectQueryRuntime extends JqxDirectRuntime, JqxQueryRuntime<QueryAst> {
  queryJsonText(query: DirectQueryInput, input: string): JqxResult<string[], JqxRuntimeError>;
}

// Canonical direct-use runtime surface layered over the MoonBit JSON-text lane.
export function runJsonText(filter: string, input: string): JqxResult<string[], JqxRuntimeError> {
  return callMoonBit<string[], string[]>(
    () => moonbit.run_json_text(filter, input),
    (value) => value,
    "run_json_text",
  );
}

export function runJsonTextStream(
  filter: string,
  input: string | AsyncIterable<string>,
): JqxResultStream<string, JqxRuntimeError> {
  return (async function* () {
    let session: unknown;
    try {
      const created = fromMoonBitResult<unknown, unknown>(
        moonbit.stream_new(filter),
        (value) => value,
        "stream_new",
      );
      if (!created.ok) {
        yield created;
        return;
      }
      session = created.value;
    } catch (error) {
      yield {
        ok: false,
        error: normalizeRuntimeError(error, "stream_new failed"),
      };
      return;
    }
    yield* fromMoonBitStringStream(session, toAsyncChunks(input));
  })();
}

export function run<Input extends Json, Filter extends string>(
  filter: Filter,
  input: Input,
): JqxResult<InferJqOutput<Input, Filter, "json">[], JqxRuntimeError>;
export function run(filter: string, input: Json): JqxResult<Json[], JqxRuntimeError>;
export function run(filter: string, input: Json): JqxResult<Json[], JqxRuntimeError> {
  const encoded = encodeRuntimeInput(input);
  if (!encoded.ok) {
    return encoded;
  }
  const runtimeOut = runJsonText(filter, encoded.value);
  if (!runtimeOut.ok) {
    return runtimeOut;
  }
  return decodeRuntimeOutputs(runtimeOut.value);
}

export function compile<Filter extends string>(
  filter: Filter,
): JqxResult<CompiledFilter<Filter>, JqxRuntimeError>;
export function compile(filter: string): JqxResult<CompiledFilter, JqxRuntimeError>;
export function compile<Filter extends string>(
  filter: Filter,
): JqxResult<CompiledFilter<Filter>, JqxRuntimeError> {
  return callMoonBit<unknown, CompiledFilter<Filter>>(
    () => moonbit.try_compile(filter),
    (value) => new CompiledFilter<Filter>(value),
    "compile",
  );
}

export function parseJson(input: string): JqxResult<Json, JqxRuntimeError> {
  return parseRuntimeJsonText(input);
}

export function isValidJson(input: string): boolean {
  return parseRuntimeJsonText(input).ok;
}

export const runtime: JqxDirectRuntime = {
  run,
  runJsonText,
  runJsonTextStream,
  compile,
  parseJson,
  isValidJson,
};

// Query helpers stay on the root package, but they are a secondary lane beside the direct filter runtime.
export function queryJsonText(
  query: DirectQueryInput,
  input: string,
): JqxResult<string[], JqxRuntimeError> {
  const compiled = compileDirectQuery(query);
  if (!compiled.ok) {
    return compiled;
  }
  return callMoonBit<string[], string[]>(
    () => moonbit.query_json_text(compiled.value, input),
    (value) => value,
    "query_json_text",
  );
}

export function query<Q extends TypedDslQuery>(
  query: Q,
  input: Json,
): JqxResult<TypedDslQueryOutput<Q>[], JqxRuntimeError>;
export function query(query: QueryAst, input: Json): JqxResult<Json[], JqxRuntimeError>;
export function query(query: DirectQueryInput, input: Json): JqxResult<Json[], JqxRuntimeError> {
  const encoded = encodeRuntimeInput(input);
  if (!encoded.ok) {
    return encoded;
  }
  const runtimeOut = queryJsonText(query, encoded.value);
  if (!runtimeOut.ok) {
    return runtimeOut;
  }
  return decodeRuntimeOutputs(runtimeOut.value);
}

const directQuery: JqxDirectQueryRuntime["query"] = query;
const directQueryJsonText: JqxDirectQueryRuntime["queryJsonText"] = queryJsonText;

export const queryRuntime: JqxDirectQueryRuntime = {
  ...runtime,
  query: directQuery,
  queryJsonText: directQueryJsonText,
};
