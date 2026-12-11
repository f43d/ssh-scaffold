# Session end — handoff & journal ritual (full)

At the end of the session (task done, or the user says to wrap up):

1. Append `journal/<date>-<slug>.md` from the template (`templates/journal-entry.md`,
   reproduced in the per-host repo). Slug: kebab-case of the task, e.g.
   `banip-crowdsec-outage`. Fill `date`, `host`, `type`, `services`, `status`
   (`resolved | workaround | open`) and the fixed headings — Symptom, Diagnosis,
   Root cause, Fix, Verification, Faults hit — with verbatim commands and
   evidence.
2. Update `HANDOFF.md`: set the Last session pointer to the new entry, refresh
   Open items (keep `status: open` items), refresh Host health (services up/down,
   disk). Never put secrets in it.
3. Commit **locally**:

```
git add journal/ HANDOFF.md session.log
git commit -m "journal: <slug>"
```

4. Ask the user whether to push to the GitHub backup. **Never push unasked.**
