# Contributing

Issues and pull requests are welcome. Include the app version, Windows version, local/remote mode and steps to reproduce a problem. Remove hostnames, usernames, credentials and private paths from shared diagnostics.

Build with `Build.ps1` and run `Test.ps1` before submitting a change. Use disposable sites for manual tests, stop them before cleanup and verify that unrelated sites remain unchanged.

Keep process status separate from HTTP status. A name, port or PID alone must never grant process control. Preserve exact identity checks, account ownership, revision conflicts and pending-request reconciliation.

Keep installation-specific settings, catalogs and company artwork out of the repository. Contributions are provided under the project's MIT license.
