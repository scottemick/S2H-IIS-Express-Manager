# SE 12-08-26 - Run within the configured target installation and the current Windows account.
[CmdletBinding()]
param([ValidateSet('Refresh','Start','Stop','Restart','AddSite','EditSite','RemoveSite','CreateSite')][string]$Action='Refresh',[string]$SiteId='', [Parameter(Mandatory=$true)][string]$ResultPath)
$ErrorActionPreference='Stop'
$mutex=$null; $held=$false; $exitCode=0
$workerPrincipal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$result=[ordered]@{ Ok=$false; Message=''; Host=$env:COMPUTERNAME; Identity=[Security.Principal.WindowsIdentity]::GetCurrent().Name; CheckedUtc=[DateTime]::UtcNow.ToString('o'); WorkerVersion='2026-12-08.5'; WorkerSessionId=[Diagnostics.Process]::GetCurrentProcess().SessionId; WorkerIsAdministrator=$workerPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator); Action=$Action; SiteId=$SiteId; Sites=@(); Catalog=@(); CatalogRevision=''; CatalogChanged=$false; NativeExitCode=$null; Complete=$true }
try {
    . (Join-Path $PSScriptRoot 'ManagerSettings.ps1')
    $settings=Get-ManagerSettings $PSScriptRoot
    if(-not $settings.IsLocal -or $settings.ServerDirectory -ine [IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')){throw 'Run the worker from the configured installation on its target computer.'}
    $expectedRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'Requests')) + '\'
    $fullResult=[IO.Path]::GetFullPath($ResultPath)
    if (-not $fullResult.StartsWith($expectedRoot,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($fullResult) -notmatch '^[a-f0-9]{32}\.json$') { throw 'Result path is outside the manager request directory.' }
    . (Join-Path $PSScriptRoot 'SiteFunctions.ps1')
    . (Join-Path $PSScriptRoot 'CatalogFunctions.ps1')
    $mutex=New-SiteManagerMutex
    try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
    if (-not $held) { throw 'Another manager request is in progress. Wait for its receipt before trying again.' }
    $catalogPath=Join-Path $PSScriptRoot 'sites.json'
    $state=Read-SiteCatalogState $catalogPath
    $catalog=@($state.Items)
    if($Action -ne 'Refresh'){
        $inputPath=[IO.Path]::ChangeExtension($fullResult,'input.json')
        if(-not(Test-Path -LiteralPath $inputPath) -or (Get-Item -LiteralPath $inputPath).Length -gt 65536){throw 'Request details are missing or too large. Refresh before trying again.'}
        $payload=Get-Content -LiteralPath $inputPath -Raw -Encoding UTF8|ConvertFrom-Json
        if($payload.ExpectedRevision -cne $state.Revision){throw 'The site list changed since this request was prepared. Refresh before trying again; no changes were made.'}
    }
    if($Action -in @('AddSite','EditSite','RemoveSite','CreateSite')){
        if($payload.Site.Id -cne $SiteId){throw 'The requested site does not match the edit details.'}
        $result.Message=Invoke-SiteCatalogChange $Action $payload $PSScriptRoot
        $result.CatalogChanged=$true
        $state=Read-SiteCatalogState $catalogPath;$catalog=@($state.Items)
    }elseif ($Action -ne 'Refresh') {
        $selected=@($catalog | Where-Object Id -eq $SiteId)
        if ($selected.Count -ne 1) { throw 'Select a registered site.' }
        $result.Message=Invoke-SiteControl $selected[0] $Action
    } else { $result.Message='Status refreshed.' }
    $result.Catalog=$catalog
    $result.CatalogRevision=$state.Revision
    $result.Sites=@(Get-SiteSnapshot $catalog)
    $visibleIis=@(Get-CimInstance Win32_Process -Filter "Name = 'iisexpress.exe'")
    $result.ProcessInspection=@($visibleIis|ForEach-Object{[ordered]@{Pid=$_.ProcessId;ImagePathVisible=[bool]$_.ExecutablePath;CommandLineVisible=[bool]$_.CommandLine}})
    $result.Ok=$true
} catch {
    $result.Message=$(if($result.CatalogChanged){'The site list was saved, but status refresh failed: '}else{''})+$_.Exception.Message; $exitCode=1
} finally {
    if ($held) { $mutex.ReleaseMutex() }; if ($null -ne $mutex) { $mutex.Dispose() }
    # SE 12-08-26 - Publish an atomic completion receipt, even after a control failure. No configuration contents are logged.
    if ($fullResult -and $expectedRoot -and $fullResult.StartsWith($expectedRoot,[StringComparison]::OrdinalIgnoreCase)) {
        $json=$result | ConvertTo-Json -Depth 7
        [IO.File]::WriteAllText($fullResult + '.tmp',$json,(New-Object Text.UTF8Encoding($false)))
        [IO.File]::Move($fullResult + '.tmp',$fullResult)
        Add-Content -LiteralPath (Join-Path $PSScriptRoot 'Actions.jsonl') -Value ([pscustomobject]$result | Select-Object CheckedUtc,Host,Identity,Action,SiteId,Ok,Message,NativeExitCode | ConvertTo-Json -Compress) -Encoding UTF8
    }
}
exit $exitCode
