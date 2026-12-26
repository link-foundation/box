---
bump: patch
---

Allow maintainers to verify replacement registry credentials on main without publishing. Check release action changes, distinguish permission failures from token expiry, and reject misleading platform evidence.

Validate runtime installer downloads before execution. Recover from unavailable GitHub raw downloads for NVM, pyenv and Homebrew. Retry patchperl separately and fail disk measurements when a required runtime installation fails.
