# GEMINI.md

Start with **docs/GEMINI_HANDOFF.md**: the complete handoff for this project (purpose,
design, architecture, hosting, deploy controls, open work).

Then read `CLAUDE.md` in this folder. It was written for another agent, but every rule in it
is the project's standing rule and applies to you as written. The runbooks it refers to as
"skills" are plain markdown files at `.claude/skills/wss-*/SKILL.md`; read
`wss-orientation` first, then the one for the area you are about to change.

Three things before anything else:

- Production is live and takes real payments. Do not deploy, merge or approve anything
  unless the owner asks.
- The repository is public. Never commit or print a secret, a server address, customer data
  or an email address.
- Give the owner one exact command at a time, and reuse existing site copy rather than
  writing new copy.
