# EkispertInstaller

| Folder | Content |
|---|---|
| EkispertAutoUpgrade | Ekispert Web Service auto-upgrade tool (Windows setup + Linux scripts), current version 1.0.33 |
| EkispertFileTransfer | Early upload script |
| ekispert-install-kit | Original Linux install kit (install / update / schedule / uninstall) |
| release/1.0.33 | Release notes, zip checksum and setup screen captures |

## Not stored in git

- Vendor package `exp-web-service-*.tar.gz` and the production zip (449 MB): obtain from Val Laboratory under its license.
- SSH.NET and its dependencies (used by `windows/setup`): after cloning run `Restore-ThirdParty.ps1`
  (SSH.NET 2026.0.1, BouncyCastle.Cryptography 2.7.0, Microsoft.Extensions.DependencyInjection.Abstractions 8.0.2,
  Microsoft.Extensions.Logging.Abstractions 8.0.3, from nuget.org).
- Runtime logs.
