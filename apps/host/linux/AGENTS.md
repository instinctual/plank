# PLANK Linux Host

Read the [repository guidelines](../../../AGENTS.md) and [handoff](../../../HANDOFF.md).
Use the [Linux Builder](../../../docs/development/build/local-linux.md) for
trusted Rocky RPMs. Follow the [release runbook](../../../docs/development/build/release-build-runbook.md)
for Native10 checks, hosted fallback and hardware qualification.

- Prefix local CMake build directories with `cmake-build-`.
- Follow `.clang-format`. Update required Doxygen comments with `@brief`,
  applicable `@param` and `@return` tags, and `///<` for inline comments.
- Add or update GoogleTest cases for all changed code. Aim for 100% coverage
  of changes. The test binary is `tests/test_sunshine` in the build directory.
- Edit only `en` localization, excluding variants such as `en-US`.
- Create issues or PRs only when requested, in the contributor's fork.
  Never file them in the LizardByte organization.
