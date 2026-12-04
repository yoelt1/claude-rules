---
name: check
description: Check finished work at the right depth. Use when the user types /check, asks to "run the checker", or before saying high-stakes work (final house drawings or measurements) or legal work is done.
---

# Check work at the right depth (owner, 3 Dec 2026: checker only for high-stakes and legal work; Codex stays blocked. Owner, 3 Dec evening: cut "the rules that are adding so much time without much need": invoices and money get an independent recompute, not the checker)

Depth follows what could go wrong (code.claude.com/docs/en/best-practices, read live 3 Dec 2026; claude.dev/blog/how-the-claude-code-team-thinks-about-verification, 16 Nov 2026).

## 1. Work with numbers, money, measurements or code: your own pass/fail check
Run one cheap check that can fail (tests, totals reconcile, dates match the source, measurement matches the survey). Show the command and its output. No helper agent.
For invoices and other money figures, the check recomputes every total from the source, separately from how you made them (a second script, not a re-read).

## 2. High-stakes or legal work, or when the owner asks: the checker agent
High stakes = house drawings or measurements presented as final. Legal = any legal-case work.
Start the `checker` agent with only the project folder's absolute path and the output paths (from `## Outputs` in BRIEF.md if there is one, else list them). Send no summary of your reasoning. Show its report from `PROJECT:` to `VERDICT:` word for word, then the MAJOR and MINOR findings as a numbered list.
Fix MAJOR findings. List MINOR ones; fix one only if it changes something the owner will use. MINOR fixes need no re-check. At most 2 runs; if the second still has MAJOR findings, stop and bring them to the owner.

If a fix involves money, sending, publishing, deleting, installing outside tools, legal or health matters, or a design or taste choice the owner makes, list it and ask instead of fixing.
