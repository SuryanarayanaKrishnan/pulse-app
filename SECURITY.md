# Security policy

## Reporting a security issue

Please report security issues privately through GitHub's private reporting
form: <https://github.com/SuryanarayanaKrishnan/pulse-app/security/advisories/new>
(also reachable from the repository's **Security** tab). This keeps the details
between you and the maintainer until a fix is available.

Please do not open a public issue, pull request or discussion for a security
report.

A useful report includes:

- what is affected (app screen, platform and build, or file in this repository)
- steps to reproduce, using test data only
- what you expected and what happened instead

The maintainer replies in the private report and keeps it updated until it is
resolved.

## Supported versions

Fixes go into `main` and ship in the next tester builds (`android-latest`,
`ios-latest`). Older builds are not patched separately.

## Scope

Pulse keeps personal finance data on the person's device. Reports about how the
app stores, syncs, backs up or protects that data, about its sign-in, and about
this repository's CI and release process are all in scope. Please never include
real personal, card or bank data in a report.
