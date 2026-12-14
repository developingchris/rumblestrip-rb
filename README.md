# rumblestrip

A local, CODEOWNERS-aware diff linter inspired by [Danger](https://github.com/danger/danger).
Write **Strips** in a `Rumblefile`; each one inspects what changed on your branch and
warns or fails on heuristic rules, scoped to the teams named in `CODEOWNERS`.

> Status: 0.2 — early and unstable. The API will change before 1.0.

```ruby
strip "Jobs must not grow private methods", team: "@org/integrations" do
  changed("app/jobs/**/*_job.rb").each do |file|
    diff(file).added_lines.select { |l| l.text =~ /\A\s*private\b/ }.each do |l|
      fail "Extract a service object", file: file, line: l.number
    end
  end
end
```

```
gem install rumblestrip
rumble init     # writes an example Rumblefile
rumble          # diff vs origin/HEAD (incl. uncommitted work); exits 1 on failures
rumble -t @org/integrations
rumble -q       # failures only
rumble --json   # banner line, then one JSON document
```

### Block commits and pushes on failures

```
rumble install-hooks            # .githooks/pre-commit + pre-push run `rumble -q`; sets core.hooksPath
rumble install-hooks --claude   # also adds a Claude Code PreToolUse gate to .claude/settings.json
```

The git hooks abort `git commit` / `git push` when any strip fails. The Claude gate (`rumble gate`)
reads the tool call from stdin and, for `git commit` / `git push`, exits 2 with the failures on
stderr so the agent can fix them. Only failures block; warnings never do. `RUMBLE_SKIP=1` bypasses
both. Existing hooks that rumble didn't write are left alone unless you pass `--force`; use
`--hooks-dir DIR` to pick a directory other than `.githooks`. Other clones need
`git config core.hooksPath .githooks` once.

### Split strips across files

A large team can keep strips in separate files and `import` them from the root `Rumblefile`:

```ruby
# Rumblefile
import "rumble/shared.rumble"

team "@org/integrations" do
  import "rumble/integrations/*.rumble" # these strips are scoped to @org/integrations
end
```

- Paths and globs are relative to the file doing the import, so imported files can import others.
- A path or glob that matches nothing is an error, so a typo can't silently drop checks.
- A file is evaluated once per team, so overlapping globs and import cycles are safe.
- `helpers` are shared by every strip, whichever file defines them; a later method of the same name wins.

Add a `CODEOWNERS` rule such as `rumble/integrations/ @org/integrations` so each team reviews its own strips.

See `examples/Rumblefile` for the available DSL.
