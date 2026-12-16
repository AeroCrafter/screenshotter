# Security Policy

## Supported versions

Security fixes are released for the latest minor version. Sparkle delivers updates automatically to users who keep
automatic update checks enabled.

## Reporting a vulnerability

Please **do not** open a public issue. Report vulnerabilities privately through
[GitHub Security Advisories](https://github.com/teamsnaptiva/screenshotter/security/advisories/new).

Include a description, affected version, macOS version and steps to reproduce. We aim to acknowledge reports within
3 days and to publish a fix or mitigation within 30 days, crediting you unless you prefer otherwise.

## Scope

Of particular interest: anything that could leak screen content, files written outside the configured folders,
the `screenshotter://` URL scheme, project file parsing (`.screenshotter` packages) and the update mechanism.
