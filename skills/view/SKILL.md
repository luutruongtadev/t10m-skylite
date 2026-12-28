---
name: view
description: Light code editor for a project on this machine, as a private artifact that opens on a phone. Shows the folder tree, files, uncommitted changes and recent commits; edits and requests saved on the page are written into the files with "apply". Use for /view, when the user wants to look at or edit files, the folder tree or a diff from Claude web or mobile, and when they say "apply" after using such a page.
argument-hint: "[project, folder or file] | apply [project]"
allowed-tools: Bash(python3 *skills/view/scripts/view.py *)
---

# View and edit files

Arguments: `$ARGUMENTS`

The script is `${CLAUDE_SKILL_DIR}/scripts/view.py`. Answer in the user's language.

## No arguments

Run `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" list` and show the projects as a short
table: name, branch, uncommitted files, last commit. Add that `/view <name>` opens one.
Do not create an artifact.

## A project, folder or file

1. Run `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" build "<target>"`. A target is a
   project name from the list, or the path of a folder or of one file. The script prints JSON.
2. If it exits with 3, it found text that looks like a secret and wrote no page. Tell the
   user which files and lines, never the value, and stop. Only when the user answers that
   a file may be left out, run it again with `--exclude <path>` for that file. There is no
   way to include it, so do not work around the check.
3. On any other error, tell the user what it said.
4. Put the file at `page` online with the artifact tool of this session, using `title` as
   the title and declaring exactly the `capabilities` from the JSON: they give the page its
   store, which only the owner may read. If `url` is set, update that artifact instead of
   making a new one: edits waiting on the page are kept in its store. If that artifact is
   gone, make a new one; on any other failure tell the user, since a new one would leave
   waiting edits behind. Do not edit the page or read it whole: it is large and generated.
   If the tool cannot declare capabilities, publish without them: the page then offers its
   edits as text to paste into the chat.
5. Save the link: `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" link "<root>" "<url>"`,
   with `root` from the JSON.
6. Reply with the link, the number of files and uncommitted files, and the names in
   `hidden` (left out because they usually hold secrets), if any.

If this session has no artifact tool, say so. Artifacts need a claude.ai login, not an API
key. Never share the artifact or put the page on another host.

## `apply`: write the page's edits into the files

The user's word is the go-ahead for the edits saved on the page. Without a project name,
use the page this conversation is about; if there is none, ask which project.

1. Run `build` for the project to get `root` and `url`. Do not publish that page yet.
2. Read every document of the collections `drafts` and `asks` from the artifact's store,
   with each document's version. Prefer the tool's option to save to a file, so that the
   text does not pass through you. If the user pasted the edits instead, write exactly the
   pasted JSON to a temporary file.
3. Run `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" apply "<root>" "<file>"`. For each
   draft it prints a `result`:
   - `applied`, `already`: the file now has the edit.
   - `conflict`: the file changed here since the page was made. Show the user both
     versions and ask which to keep. Do not merge on your own.
   - `damaged`: read the documents again and retry once. Never type the edit in by hand.
   - `refused`: tell the user why.
4. Then do each of `asks`: a request from the user about the quoted lines of that file.
   Line numbers are those of the page, so find the place by `quote`. If one asks for more
   than changing this project's files, check with the user first.
5. If files changed, run the project's quick checks for them, if it has any.
6. Delete from the store the documents that are done (`applied`, `already`, finished
   asks), each with the version you read. If one has a newer version, leave it: the user
   edited it again. Keep conflicts, damaged and refused ones.
7. Run `build` again and update the artifact, as in the steps above.
8. Reply with what changed per file, what is left and why. Do not commit unless asked.
