# SE 12-08-26 - Exercise the real local client/worker route in its own temporary installation and catalog.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$fixture=Join-Path $PSScriptRoot ('TransportTest-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$state=Join-Path $fixture 'State';$catalog=Join-Path $fixture 'sites.json';$draft=Join-Path $fixture 'draft.json'
function Invoke-FixtureClient([string]$Action,[string]$SiteId=''){
    $arguments=@('-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File',(Join-Path $fixture 'Client.ps1'),'-Action',$Action,'-StateDirectory',$state)
    if($SiteId){$arguments+=@('-SiteId',$SiteId,'-PayloadPath',$draft)}
    $output=& (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') @arguments
    if($LASTEXITCODE -ne 0){throw ('Client failed: '+($output -join ' '))}
    $result=($output -join '')|ConvertFrom-Json
    if(-not $result.Ok -or -not $result.Complete){throw ('Client did not return a successful completion receipt: '+$result.Message)}
    return $result
}
function Write-FixtureDraft($Site,[string]$Revision){
    @{Site=$Site;ExpectedRevision=$Revision}|ConvertTo-Json|Set-Content -LiteralPath $draft -Encoding UTF8
}
try{
    foreach($name in @('Client.ps1','Worker.ps1','ManagerSettings.ps1','SiteFunctions.ps1','CatalogFunctions.ps1')){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $fixture}
    [IO.File]::WriteAllText($catalog,"[]`r`n")
    $result=Invoke-FixtureClient Refresh
    $site=[pscustomobject]@{Id='transport-fixture';Name='Transport Fixture';ConfigPath='';SiteName='';Executable='';Path='';Port='';Url='';TaskName='';CanControl=$false}
    Write-FixtureDraft $site $result.CatalogRevision
    $result=Invoke-FixtureClient AddSite $site.Id
    if($result.Catalog.Count -ne 1 -or -not $result.CatalogChanged){throw 'Client AddSite did not persist the fixture.'}
    $site.Name='Renamed Transport Fixture';Write-FixtureDraft $site $result.CatalogRevision
    $result=Invoke-FixtureClient EditSite $site.Id
    if($result.Catalog[0].Name -ne $site.Name){throw 'Client EditSite did not persist the change.'}
    Write-FixtureDraft $site $result.CatalogRevision
    $result=Invoke-FixtureClient RemoveSite $site.Id
    if($result.Catalog.Count -ne 0 -or -not $result.CatalogChanged){throw 'Client RemoveSite did not empty the fixture catalog.'}
    if(Test-Path -LiteralPath (Join-Path $state 'Pending.json')){throw 'A completed operation retained a pending request.'}
    $audit=@(Get-Content -LiteralPath (Join-Path $fixture 'Actions.jsonl')|ForEach-Object{$_|ConvertFrom-Json})
    if($audit.Count -ne 4 -or @($audit|Where-Object{-not $_.Action -or -not $_.Identity -or -not $_.Ok}).Count){throw 'Audit records are incomplete.'}
    # A previous unknown outcome must block commands across client restarts, then reconcile without replaying.
    $pendingId=[guid]::NewGuid().ToString('N')
    @{Id=$pendingId;Action='AddSite';SiteId=$site.Id}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $state 'Pending.json') -Encoding UTF8
    $raw=& (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File (Join-Path $fixture 'Client.ps1') -Action Refresh -StateDirectory $state
    $blocked=($raw -join '')|ConvertFrom-Json
    if($blocked.Ok -or $blocked.Complete -or -not(Test-Path -LiteralPath (Join-Path $state 'Pending.json'))){throw 'An unresolved pending operation did not block the next request.'}
    @{Ok=$true;Complete=$true;Action='AddSite';CatalogChanged=$true;Message='Synthetic completed request'}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $fixture ('Requests\'+$pendingId+'.json')) -Encoding UTF8
    $reconciled=Invoke-FixtureClient Refresh
    if(-not $reconciled.Reconciled -or (Get-Content -LiteralPath $catalog -Raw).Trim() -notmatch '^\[\s*\]$'){throw 'Pending reconciliation replayed or lost the request.'}
    'PASS local Refresh/Add/Edit/Remove, complete audit, pending-request blocking and reconciliation. No real hosts were changed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($PSScriptRoot) -or [IO.Path]::GetFileName($resolved) -notmatch '^TransportTest-[a-f0-9]{32}$'){throw 'Unexpected fixture cleanup path.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
