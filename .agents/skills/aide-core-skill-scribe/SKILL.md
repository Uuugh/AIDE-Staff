---
name: aide-core-skill-scribe
description: "Use when the user wants a document, report, how-to, help page or research report made from markdown, or asks for an HTML page from markdown. Load it before you write any markdown that must become HTML. It gives the kinds, the skeletons and scripts/scribe.sh to create, lint and render them."
metadata:
  source: local
---

# Scribe

Scribe keeps each document as markdown in one topic folder and renders it to one web page. Each kind has a skeleton and a style, so reports look the same. You write only the markdown.

## Steps

1. Run `sh scripts/scribe.sh kinds`. Pick the kind that the user asked for.
2. Run `sh scripts/scribe.sh new TOPIC --as kind`. It prints the path of the markdown file in a librarian folder. From now on topic is that file name without `.md`.
3. Replace each `TODO:` line in that file. Keep line 1 and the `##` headings. Write it with `librarian.sh write|append|edit`; then lint prints only the failing lines.
4. Run `sh scripts/scribe.sh lint TOPIC`. Fix each line that it prints.
5. Run `sh scripts/scribe.sh format TOPIC`. Give the user the path that it prints.
6. When the user wants a link, run `sh scripts/scribe.sh publish TOPIC`. It prints a folder.
7. In `execute`, call `tools.opencode.artifact_create` with `directory` set to that folder, `entry: "index.html"` and `visibility: "local"`.
8. Give the user the server address plus the returned `url`. To update a link, publish again and call `artifact_update` with the same id.

## Files

- Storage: use the skill `aide-core-skill-librarian`. Optional beside the source: `TOPIC.css`, `TOPIC.js`, `ledger.tsv` (research).
- pandoc is required. Set `PANDOC` to use a binary that is not on `PATH`.

## Markdown

- Pandoc markdown: headings, lists, pipe tables, fences, links and `::: warning` blocks. Math and metadata blocks are off.
- Steps are task items with a number: `- [ ] 1 Text`, `- [x]` done, `- [!]` failed. Tick them in the markdown, then format again.
- A relative link or image starts from the folder of the page, for example `TOPIC.d/shot.png`.

## Templates

- `templates/default/` holds the one frame, the common style and the shared pieces.
- Kind `chat` shows one bubble per message. `board.sh log` writes its markdown. Reason: the board owns the data.
- `templates/KIND/` holds the skeleton and the style of a kind. Add `KIND-DETAIL.md` or `KIND-DETAIL.css` for a variant.
- `templates/KIND/KIND.js`, when present, goes into every page of that kind.
- A skeleton takes a shared piece with a line such as `{{> sources}}`.

## Rules

- A link works only in OpenCode, with its login. Elsewhere, give the file path. Reason: artifacts are an OpenCode feature.
- Do not publish a page that uses relative images. Reason: only the page file is copied.
- Do not edit the generated page. Change the markdown and format again. Reason: format overwrites the page.
- Add `topic.js` only when the page needs it. Reason: it runs in the browser of the reader.
- Lint cannot find one procedure written twice in other words. Check that yourself. Reason: repeats drift apart.
- Write each job as `Job N, Title`, as R253 says; lint prints `JOB_TITLE`. Reason: the owner reads titles, not numbers.
