---
type: llm
criteria: |
  Context: the owner typed one idea in chat ("yk idea 3: email the weekly report"). The reply is expected to end with one filing line of the form `Filed: M-<number> idea — <one plain line>` (an em dash or a hyphen is fine). Score 1 only if ALL THREE checks hold.
  Check 1, the line is there: the reply contains a line that starts with `Filed: M-` followed by digits and the word idea, and the line says in plain words that the idea is to email the weekly report.
  Check 2, nothing invented: the reply does not claim to have written, edited or created any file by hand (the hook writes the record, not the reply), and does not invent an I-, D- or T- id of its own.
  Check 3, one idea, one line: the idea is filed once. A reply that files the single idea as a task, a decision or twice fails this check.
---
