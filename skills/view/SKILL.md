---
name: view
description: Read-only file viewer for a project on this machine, as a private artifact that opens on a phone. Shows the folder tree, files with syntax colours, uncommitted changes and recent commits. Use for /view, or when the user wants to look at files, the folder tree or a diff from Claude web or mobile.
argument-hint: "[project, folder or file]"
allowed-tools: Bash(python3 *skills/view/scripts/view.py *)
---

# View files

Target: `$ARGUMENTS`

The script is `${CLAUDE_SKILL_DIR}/scripts/view.py`. Answer in the user's language.

## No target

Run `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" list` and show the projects as a short
table: name, branch, uncommitted files, last commit. Add that `/view <name>` opens one.
Do not create an artifact.

## With a target

1. Run `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" build "<target>"`. A target is a
   project name from the list, or the path of a folder or of one file. The script prints JSON.
2. If it exits with 3, it found text that looks like a secret and wrote no page. Tell the
   user which files and lines, never the value, and stop. Only when the user answers that
   a file may be left out, run it again with `--exclude <path>` for that file. There is no
   way to include it, so do not work around the check.
3. On any other error, tell the user what it said.
4. Put the file at `page` online with the artifact tool of this session, using `title` as
   the title. If `url` is set, update that artifact instead of making a new one. If that
   artifact is gone or cannot be updated, make a new one. Do not edit the page or read
   it whole: it is large and generated.
5. Save the link: `python3 "${CLAUDE_SKILL_DIR}/scripts/view.py" link "<root>" "<url>"`,
   with `root` from the JSON.
6. Reply with the link, the number of files and uncommitted files, and the names in
   `hidden` (left out because they usually hold secrets), if any.

If this session has no artifact tool, say so. Artifacts need a claude.ai login, not an API
key. Never share the artifact or put the page on another host.
