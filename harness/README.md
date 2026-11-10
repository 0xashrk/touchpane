# Touchpane agent harness

This app's own skills live in `harness/skills/<name>/SKILL.md` (procedures specific to Touchpane). Generic iOS skills
and the rules they follow are in Ash's private `ios-harness` repo. Link this app's skills for agent sessions:

```sh
sh harness/install.sh
```

Keep them current: when the code changes a procedure, update the skill in the same commit.
