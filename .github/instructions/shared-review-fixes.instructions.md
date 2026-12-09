Fix actionable High and Medium Copilot review comments within the requested
scope. Follow the user's instructions and do not make unrelated changes.

In the pull request description, add a `Review comments not fixed` heading
and a table with exactly these columns:

| Severity | File and line | Comment (one line) | Reason | Follow-up |
|---|---|---|---|---|

Include each comment not fixed, its location, a one-line description and the
reason it was not fixed. Set `Follow-up` to `yes` when a separate issue is
needed, or `no` otherwise. At most the first three `yes` rows produce issues.
Escape literal pipes in table cells as `\|`.
