// LangGraph, from one place and one copy per process: the bundle (bundle.mjs) when there is a usable one, else node_modules.
// Never import these packages anywhere else: a second copy has its own classes and its own `interrupt`.
import { existsSync } from "node:fs";
import { bundle } from "./bundle.mjs";

type Deps = typeof import("@langchain/langgraph") & Pick<typeof import("@langchain/langgraph-checkpoint-sqlite"), "SqliteSaver">;
const fromBundle: Deps | null = existsSync(bundle) ? await import(bundle.href).catch(() => null) : null;
export const { Annotation, Command, END, START, StateGraph, interrupt, SqliteSaver } = fromBundle ??
	{ ...await import("@langchain/langgraph"), ...await import("@langchain/langgraph-checkpoint-sqlite") } as Deps;
