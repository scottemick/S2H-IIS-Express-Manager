# S2H IIS Express Manager

A lightweight Windows desktop dashboard for IIS Express, by **Scott Emick (S2H)**.

IIS Express is useful for development, but managing several independent sites can mean juggling Visual Studio projects, configuration files, console windows and tray icons. This app puts the common site-management tasks in one window.

**Free and open source under the MIT license.** This is an early release; features and packaging are still being refined.

![S2H IIS Express Manager](docs/manager.png)

## Features

- Register an existing IIS Express configuration and its exact site name.
- Create a dedicated configuration from an existing project folder.
- Observe an existing `/path` and `/port` host, or save a placeholder for later.
- Add, edit and remove site registrations.
- Start, stop and restart verified, dedicated hosts asynchronously.
- See process state and HTTP response separately, and open the site, files or logs.
- Use the built-in Foldspace icon and splash, or apply your own company branding.
- Run locally, or connect to another Windows computer through existing Windows authentication and DCOM access.

The app does not build projects or publish website content. New configurations use x86 IIS Express, .NET Framework 4 integrated mode and localhost HTTP. HTTPS, certificates, URL reservations, firewall rules and network bindings require separate configuration.

## Build and run

Build on Windows with a .NET SDK and the **.NET Framework 4.8 Developer Pack** installed. Running the app needs .NET Framework 4.8 and Windows PowerShell 5.1. Install IIS Express on the computer that hosts the sites.

```powershell
.\Build.ps1
.\bin\S2HIisExpressManager.exe
```

The `bin` folder is a portable installation. It starts with an empty catalog and manages the local computer by default. Keep it in a folder the owning Windows account can write to.

To copy it to a dedicated installation folder and create Desktop and Start menu shortcuts:

```powershell
.\Install.ps1 -CreateShortcuts
```

The default destination is `%LOCALAPPDATA%\S2H\IisExpressManager`. An optional `-Destination` selects another folder. Rebuilds and installation updates preserve existing catalogs, manager settings and company branding.

If local policy prevents running the build script, use an execution policy approved for your environment. The application requests `RemoteSigned` only for its child PowerShell processes; it does not change persistent policy or override Group Policy. Downloaded unsigned scripts may need to be unblocked after you review and trust the package.

## Add a site

Choose **Add site**, then select one of these modes:

1. **Register existing configuration:** supply the full `applicationhost.config` path, exact IIS site name, IIS Express executable, and optional browser URL and existing scheduled task.
2. **Create new from a project folder:** supply an existing folder and an unused HTTP port from 1024 through 65535. The app creates a dedicated configuration under its `Hosts` folder. With controls enabled, it also creates an on-demand scheduled task for the current Windows account. That account must be signed in; there is no automatic startup trigger or stored password.
3. **Observe an existing folder / port host:** record a host started with `/path` and `/port`. Observation-only entries never acquire process controls.

Saving does not start or restart a host. Use **Start** separately when ready. Stop the original host before changing its hosting details.

**Remove deletes only the manager registration.** It preserves project files, configuration, scheduled task and any running host. Stop a host before retiring it, then remove its dedicated files/task separately if you no longer need them.

## Status and control

Process status and HTTP response answer different questions. A running process may return an error; a responding URL may belong to another listener. An HTTP response alone never grants process control.

The app verifies executable, configuration, site arguments and Windows ownership before controlling a process. It rechecks creation time before stopping a PID. When Windows hides process metadata, the app reports an unverified state and disables direct controls; an exact matching scheduled task can provide a verified lifecycle target. It does not elevate itself.

Use one Windows owner for each installation and catalog. Other accounts' processes and tasks cannot be controlled. Existing x64 hosts can be observed; new managed registrations use x86.

If an operation times out, its pending record survives an app restart. Refresh reads its completion receipt without replaying the command. Inspect the exact worker/request before clearing unresolved state. Closing the app does not cancel server work or stop websites.

Catalog changes use revision checks, atomic replacement and recovery snapshots in `CatalogHistory`. Request receipts and a limited action log are stored locally. Review those records before sharing them.

## Remote computer

Install a separate copy on the hosting computer first. The remote route requires existing authenticated DCOM permissions and access to the installation folder through a Windows share. The manager does not enable remote management, change security settings or store credentials.

On the client, copy `manager.example.json` to `manager.json` beside the executable and edit it:

```json
{
  "TargetHost": "DEV-PC",
  "ServerDirectory": "C:\\Tools\\S2HIisExpressManager",
  "AccessDirectory": "\\\\DEV-PC\\Tools\\S2HIisExpressManager"
}
```

`ServerDirectory` is the local path on the host. `AccessDirectory` is the same folder through an existing share; leave it empty to derive an administrative-share path. The host copy can retain the default local settings. Site paths always refer to the host. A localhost URL must be opened in a browser on that host.

Client pending state is separated by target and installation under `%LOCALAPPDATA%\S2HIisExpressManager`.

## Company branding

Copy `branding.example.json` to `branding.json` beside the executable. Set the display name, short brand and accent colors. Add an `app.ico`, a splash image or a short muted video to the installation's `Branding` folder. See [branding options](Branding-README.txt).

Branding is independent on each computer. The default S2H profile includes the original Foldspace artwork. About and the license retain Scott Emick (S2H) attribution. Windows may keep an old pinned icon until you recreate the pin; pin the app to Start, then pin that entry to the taskbar.

Personal catalogs, host settings, company branding and runtime records are ignored by Git. Only generic examples and the S2H artwork are included in this repository.

## Validation

```powershell
.\Test.ps1
```

The suite covers exact host matching, ownership, PID reuse, hidden process metadata, restart failure paths, catalog validation and conflicts, branding isolation, last-row removal, portable settings and the real local client/worker route. Host-control tests use mocks; transport tests use disposable placeholder catalogs and do not start or stop real sites.

Version 0.2.1 fixes a grid error when removing the selected last row. The regression reproduces the error against the previous build and verifies shortened and empty lists against the fix.

## About

Scott Emick is a developer based in Cleveland, Ohio, an avid skier and crypto trader, and a Navy and Army Reserve veteran.

Copyright © 2026 Scott Emick (S2H). See [LICENSE](LICENSE).

IIS Express and Windows are Microsoft products. This project is independent and is not affiliated with or endorsed by Microsoft.
