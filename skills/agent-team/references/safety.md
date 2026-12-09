# Safety under bypass

Every session runs in bypass permissions mode. One settings rule backs the merge gate, because no role
merges:

```json
{ "permissions": { "deny": ["Bash(gh pr merge:*)"] } }
```

It belongs in `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json`, the settings of the Claude setup that runs
the team. The launch check reads it there. To test the rule once by hand,
`gh pr merge 999999999 --repo <owner>/<repo>` in a bypass session must be denied.

Everything else rests on the roles' scopes:
- the tester, and the monitor when the run has one, read prod only;
- any remediation is the user's call.
