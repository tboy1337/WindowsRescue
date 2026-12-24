# Embedded PowerShell launchers

Each PowerShell-bodied tool ships as one `.cmd` file. The batch header is the launcher. The PowerShell body sits after `:WR_PAYLOAD` and is not executed by `cmd.exe`.

## Launch sequence

1. The launcher sets a trusted working directory and keeps its current argument, preview, and elevation gates.
2. `WINDOWSRESCUE_EXTRACT` is honored before repairs. Extraction writes the payload with `CreateNew` and does not run it.
3. The launcher resolves 64-bit Windows PowerShell, including `Sysnative` on WoW64.
4. A unique staging directory is created:
   - Elevated: `%SystemRoot%\Logs\WindowsRescue_stage_*`, ACL limited to SYSTEM and Administrators.
   - Unelevated: `%LOCALAPPDATA%\WindowsRescue\stage_*`, ACL limited to the current user.
5. The shared extractor in `ps\Export-RescuePayload.ps1` reads the `.cmd` as bytes, requires CRLF, finds the last `:WR_PAYLOAD` marker, and writes `run.ps1`.
6. The payload runs with `-NoProfile -ExecutionPolicy RemoteSigned -File`.
7. The staged file and directory are deleted, and the payload exit code is returned.

Native tools such as `flush_dns.cmd` and `repair_boot.cmd` stay batch. Short helpers stay inline `-Command` strings with mirrors under `ps\`.

## Copies used by tests

`powershell\` holds the full payload of every PowerShell-bodied `.cmd`. Pester imports functions from those files. PSScriptAnalyzer runs on them. Do not point those tools at the `.cmd` files.

`ps\` holds every remaining inline `-Command` string, including the shared extractor.

The `.cmd` remains the shipped artifact. Tests extract each payload and require a byte-for-byte match with the `powershell\` copy.

## Policy and staging failures

`-ExecutionPolicy RemoteSigned` sets process-scope policy. Group Policy `Turn on Script Execution` still wins. Restricted or AllSigned therefore cannot run the unsigned staged script.

If the staging directory cannot be created, the launcher exits non-zero and does not run the payload.

## Blinter

Blinter lints the `.cmd` launchers. PowerShell after `:WR_PAYLOAD` is not batch, and `rem LINT:IGNORE` cannot be inserted there because the extractor copies those lines into the staged `.ps1`. Those payload findings, plus `optimize_windows.cmd` S003 from payload `Set-*` cmdlets, are recorded in `blinter-baseline.json`.

```powershell
blinter . --baseline blinter-baseline.json
```

Run `blinter .` without the baseline to hunt the remaining false positives.
