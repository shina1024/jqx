import bind = require("@shina1024/jqx/bind");
import root = require("@shina1024/jqx");

const directOut = root.run(".", { user: { name: "a" } });
const _directOutCheck: root.JqxResult<root.Json[], root.JqxRuntimeError> = directOut;

const compiled = root.compile(".user.name");
const _compiledCheck: root.JqxResult<
  root.CompiledFilter<".user.name">,
  root.JqxRuntimeError
> = compiled;

declare const bindingRuntime: bind.JqxJsonTextRuntime;
const jqx = bind.bindRuntime(bindingRuntime);
const _boundRunCheck: Promise<root.JqxResult<root.Json[], root.JqxRuntimeError>> = jqx.run(".", {
  user: { name: "a" },
});
type BoundRuntimeHasCompile = "compile" extends keyof typeof jqx ? true : false;
const _boundRuntimeHasCompile: BoundRuntimeHasCompile = false;
