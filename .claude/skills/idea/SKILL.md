---
name: idea
description: Turns the human's free-form idea into one or more backlog tasks in status `idea`, ready for /refine-task. Interviews the human with multiple-choice questions (each with an open-answer option) only about what an idea needs – goal, scope and split, topic, placement, dependencies, open questions – then writes the task files and BACKLOG rows. Usage: /idea "artillery should be able to fire smoke to block line of sight"
model: sonnet
---

You are capturing the human's idea `$ARGUMENTS` as backlog task(s) in status `idea`. If `$ARGUMENTS` is empty, ask the human to describe the idea (plain text, one message) and wait. An `idea` task is **not** a spec: it records the goal, the context and the open questions so that `/refine-task` can later interview for the details. Don't write acceptance criteria, don't change docs/GDD.md, no code. You do the work yourself (task files are short) – no subagents.

1. **Gather context (cheaply)**:
   - Duplicates and neighbours: grep BACKLOG.md and BACKLOG_DONE.md (done tasks) for the idea's keywords (`grep -n -i "<word>" docs/tasks/BACKLOG.md docs/tasks/BACKLOG_DONE.md | cut -c1-200`, several words) and `grep -l -i` the task files. Never read BACKLOG.md, GDD.md or ARCHITECTURE.md whole.
   - What the game already decides: `tools/doc.py gdd` lists headings, `tools/doc.py gdd "<heading>"` prints one (same for `architecture`); read only the 1–3 relevant sections. Grep `docs/CODEMAP.md` for the code the idea would touch; grep `docs/design/` for an existing mockup if it is visual.
   - Topics and tags: `grep -nE "^[A-Z][^(|]*? \([^)]*TASK-[0-9]+[a-z]? … TASK" docs/tasks/BACKLOG.md | cut -c1-120` (topic paragraphs) and `grep -n "^Tag \`" docs/tasks/BACKLOG.md | cut -c1-160` (tags).
   - Next free ID: `grep -ohE "TASK-[0-9]+" docs/tasks/BACKLOG.md docs/tasks/BACKLOG_DONE.md docs/tasks/*.md | sort -t- -k2 -n | tail -1` + 1. A split of one idea takes consecutive numbers, or `NNNa`/`NNNb` when the parts are one feature in a fixed order (like `TASK-092a`/`b`). Re-check the ID just before writing – parallel sessions share this checkout.
   - If an existing task already covers the idea, say so and ask (step 2) whether to extend that task's file (still only if it is `idea`), add a new one next to it, or drop it.
2. **Interview with AskUserQuestion** (use the tool; don't ask in plain text):
   - 1–4 questions per call, 2–4 options each; recommended option first with "(Recommended)" and a one-line trade-off in `description`; `multiSelect: true` where options aren't exclusive. Never add an "Other" option – the tool adds a free-text one. Each question stands on its own (the human may not see your earlier text) and names the idea.
   - Ask only what an idea task needs, in this order of importance:
     1. **Goal** – what the player (or the developer, for tooling) gains; offer 2–3 readings of the idea when it is ambiguous.
     2. **Scope and split** – one task or several (propose concrete pieces: e.g. rule in core / AI use / HUD; or study → implementation); what is clearly out.
     3. **Placement** – topic (from the list in step 1) and tags (e.g. `mvp` only if the human says it belongs to the MVP); priority: near the top of the backlog, after a named task, or at the end.
     4. **Dependencies** – hard (must be `done` first) vs. soft, from the related tasks you found.
     5. **Must-keeps** – any number, behaviour or look the human already has in mind (these go into the task verbatim as decisions).
   - Don't ask the details `/refine-task` will ask (exact numbers, edge cases, UI placement, test criteria) – collect them as **open questions** instead. Anything the GDD already decides is not asked – cite it.
   - At most 2 rounds (~6 questions). Point out where an answer contradicts the GDD or a hard rule in CLAUDE.md (pure core, commands only, data in `.tres`, determinism, GPU scatter, 60 FPS) and record it as an open question ("GDD change needed?") rather than resolving it.
3. **Write the task files** – one per task, `docs/tasks/TASK-NNN-<kebab-slug>.md`, in English, short (like `docs/tasks/TASK-156-converging-attacks-rule.md`), from `docs/tasks/_TEMPLATE.md` with these changes:
   - Header: `- **Status**: idea`, `Layers` (best guess, `?` where unknown), `Depends on` (hard deps first, then `(soft: …)`), `Sections` (the GDD / ARCHITECTURE headings you found), `Model` (best guess, `sonnet` unless clearly hard), `- **Topic**: <topic>`, and `- **Tags**: …` only if any.
   - `## Goal` – one or two sentences.
   - `## Context` – why now, what exists today (code / GDD / mockup / related tasks with IDs), the human's words where they matter; a split task names its sibling tasks.
   - `## Decisions so far` – the interview answers and must-keeps, dated today (verbatim for free-text answers).
   - `## Open questions (for /refine-task)` – a numbered list of what is still undecided (rules, numbers, edge cases, UI, AI, performance, GDD conflicts). This is the main output: make each question concrete.
   - `## Acceptance criteria (testable)` – "To be written in /refine-task."
   - `## Player manual` – likely impact or "none"; `## Out of scope` – from the interview; `## Implementation notes` – "_Idea only._"
4. **Backlog**: add one row per task to the table in BACKLOG.md at the chosen place (rows are in priority order; insert with Edit after the named row, or before the first row of a later status block / at the end of the table): `| [TASK-NNN](TASK-NNN-<slug>.md) | <title> | idea | <depends on> |` (plain status, the script adds the icon; keep the title prefix convention of the topic, e.g. `Real-scale look: …`). If a tag applies, add the IDs to that tag's `Tag \`…\`` line too. Run `tools/backlog.py --fix`, then `tools/backlog.py` to confirm it is consistent.
5. **Finish**: show the human a short summary – per task: ID, path, title, placement, dependencies and the open questions count – plus the suggested next step (`/refine-task TASK-NNN`). Don't commit unless asked (if committing: only the new task files and BACKLOG.md, on master, nothing else from the shared working tree – see the project memory).
