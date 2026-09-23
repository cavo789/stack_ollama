Write a Bash function `semver_gt` that takes two semantic versions and returns exit status 0 if the first is strictly greater than the second, 1 otherwise.

Requirements:
- Versions are `MAJOR.MINOR.PATCH`, optionally prefixed with `v`, optionally followed by a pre-release suffix such as `-rc.1` or `-alpha.beta`.
- Follow SemVer 2.0.0 precedence exactly: a pre-release version is lower than the same version without pre-release; pre-release identifiers are compared dot by dot; numeric identifiers compare numerically, alphanumeric ones in ASCII order; a numeric identifier is always lower than an alphanumeric one; if all shared identifiers are equal, the longer list is greater.
- Pure Bash only: no `sort -V`, no external commands.

Reply with a single ```bash code block containing only the function.
