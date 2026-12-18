---
name: cloz-wayfinder
description: Plan an effort too big for one session as a map of decision tickets and resolve them one per session until the way is clear. Human-invoked; hands off to cloz-spec, never builds.
---

Produces decisions, not deliverables (unless the map's Notes say otherwise). Local tracker: map `.scratch/<effort>/map.md`, tickets `.scratch/<effort>/decisions/NN-<slug>.md` (not `issues/`: those are build tickets). Refer to tickets by title, never by bare id.
Map = index only, sections: **Destination** (spec/decision/change it finds its way to), **Notes** (domain, skills to consult), **Decisions so far** (`[title](link): gist`), **Not yet specified** (in-scope fog not yet phrasable as a sharp question; graduates as the frontier moves), **Out of scope** (closed, one line + why). Ticket = a `## Question` sized to one session, type `research` (AFK, `research` skill) / `prototype` (HITL, `prototype`) / `grilling` (HITL, default: `grilling` + `domain-modeling`) / `task` (manual work that unblocks a decision); blocked-by edges; unblocked + unclaimed = the frontier. HITL tickets resolve only with the live human, never by answering yourself.
**Chart** (loose idea): name the destination by grilling; grill breadth-first for open decisions; no fog = no map, ask how to proceed. Write the map and the specifiable tickets (create, then wire edges); launch `research` tickets as sub-agents; stop.
**Work** (map given): load the map only; take the named ticket or the first on the frontier and CLAIM it first; resolve ONE per session (research excepted); record the answer, close it, add a pointer to Decisions so far; add new tickets, graduate fog, rule out-of-scope what lies past the destination. When the map clears, hand off to `cloz-spec`.
