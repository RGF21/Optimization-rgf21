# RGF21 OS 1.1.3 (classic right-click menu on newer Windows 11 builds)

The full classic right-click menu also writes `HKCU\Software\Classes\CLSID\{51668040-5e31-4023-bbe3-149163bd80f1}\InprocServer32` (empty default), next to the existing `{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}` key. Newer Windows 11 builds ignore the single old key.

## Unchanged
- Defaults, SupportedBuilds (22621, 22631, 26100, 26200, 26300), UniqueId, errorAction: Log on every action.
