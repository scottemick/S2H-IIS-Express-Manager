# SE 12-08-26 - Exercise catalog persistence, conflicts and validation using disposable local entries. Never invoke host controls.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'SiteFunctions.ps1')
. (Join-Path $PSScriptRoot 'CatalogFunctions.ps1')
$checks=0
function Check {param([bool]$Value,[string]$Name);if(-not $Value){throw ('FAILED '+$Name)};$script:checks++;'PASS '+$Name}
function Reject {param([scriptblock]$Code,[string]$Name);$threw=$false;try{& $Code|Out-Null}catch{$threw=$true};Check $threw $Name}
$fixture=Join-Path $PSScriptRoot ('CatalogTest-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($fixture)
$catalog=Join-Path $fixture 'sites.json';[IO.File]::WriteAllText($catalog,'[]')
$blank=[pscustomobject]@{Id='sample';Name='Sample';ConfigPath='';SiteName='';Executable='';Path='';Port='';Url='';TaskName='';CanControl=$false}
function Payload {param($Site);[pscustomobject]@{ExpectedRevision=(Get-SiteCatalogRevision $catalog);Site=$Site}}
try{
    $first=Get-SiteCatalogRevision $catalog
    $null=Invoke-SiteCatalogChange AddSite (Payload $blank) $fixture
    Check (@(Read-SiteCatalog $catalog).Count -eq 1) 'Add persists an observation-only placeholder'
    $stale=Payload $blank
    $renamed=$blank.PSObject.Copy();$renamed.Name='Renamed Café';$renamed.Url='http://localhost:8088/'
    $null=Invoke-SiteCatalogChange EditSite (Payload $renamed) $fixture
    Check ((Read-SiteCatalog $catalog).Name -eq 'Renamed Café') 'Edit persists Unicode display names and URL'
    $hash=Get-SiteCatalogRevision $catalog
    Reject {Invoke-SiteCatalogChange EditSite $stale $fixture} 'Stale editor cannot overwrite a newer catalog'
    Check ((Get-SiteCatalogRevision $catalog) -eq $hash) 'Rejected stale save leaves exact bytes unchanged'
    Reject {Invoke-SiteCatalogChange AddSite (Payload $blank) $fixture} 'Duplicate site IDs are rejected'
    $items=@(Read-SiteCatalog $catalog);$items[0]|Add-Member -NotePropertyName FutureField -NotePropertyValue 'keep';ConvertTo-Json -InputObject $items|Set-Content -LiteralPath $catalog -Encoding UTF8
    $null=Invoke-SiteCatalogChange EditSite (Payload $renamed) $fixture
    Check ((Read-SiteCatalog $catalog).FutureField -eq 'keep') 'Editing preserves unknown future fields'
    $null=Invoke-SiteCatalogChange RemoveSite (Payload $renamed) $fixture
    Check (@(Read-SiteCatalog $catalog).Count -eq 0 -and (Get-Content -LiteralPath $catalog -Raw).Trim() -match '^\[\s*\]$') 'Removing the last site persists an empty JSON array'
    Check (@(Get-ChildItem -LiteralPath (Join-Path $fixture 'CatalogHistory') -Filter '*.json').Count -eq 4) 'Each committed catalog has a recovery snapshot'
    foreach($value in @('UPPER','../escape','bad id','a;exit')){$bad=$blank.PSObject.Copy();$bad.Id=$value;Reject {ConvertTo-SiteDefinition $bad} ('Invalid ID rejected: '+$value)}
    foreach($value in @('https://user:password@example.com/','file:///C:/private','https://example.com/?token=secret','https://example.com/#token')){$bad=$blank.PSObject.Copy();$bad.Url=$value;Reject {ConvertTo-SiteDefinition $bad} 'Unsafe or credential-bearing URL rejected'}
    $bad=$blank.PSObject.Copy();$bad.CanControl='false';Reject {ConvertTo-SiteDefinition $bad} 'Control flag must be a JSON boolean'
    foreach($value in @('relative\site','\\server\share\site','E:\site:stream','E:\site" /site:other','E:\site`name','E:\%USERPROFILE%')){Reject {Assert-LocalSitePath $value 'folder'} 'External, ambiguous or command-bearing path rejected'}
    $bad=$blank.PSObject.Copy();$bad.CanControl=$true;Reject {Assert-SiteRegistration $bad @()} 'A placeholder cannot acquire process controls'
    # Simulate an external write after validation, before the second revision check.
    & {
        $fixtureCatalog=$catalog
        function Assert-SiteRegistration {param($Site,$Catalog,$Previous);[IO.File]::WriteAllText($fixtureCatalog,'[{"Id":"external","Name":"External"}]')}
        Reject {Invoke-SiteCatalogChange AddSite (Payload $blank) $fixture} 'External edits during save are detected before replacement'
    }
    Check ((Read-SiteCatalog $catalog).Id -eq 'external') 'Concurrent external entry is preserved'
    Check (@(Get-ChildItem -LiteralPath $fixture -Filter '*.tmp').Count -eq 0) 'Failed saves remove temporary files'
    & {
        $previous=[pscustomobject]@{TaskName='Verified task';Url='http://localhost:8088/'}
        function Get-SiteProcesses {param($Site);$error=New-Object InvalidOperationException('Hidden metadata');$error.Data['S2H.ProcessVisibility']=$true;throw $error}
        function Get-SiteTask {param($Site);[pscustomobject]@{State='Ready'}}
        function Get-SiteWebStatus {param($Url);'Unavailable (ConnectFailure)'}
        Assert-SiteHostRetargetable $previous;Check $true 'A verified stopped task with no endpoint permits retargeting despite unrelated hidden processes'
        function Get-SiteTask {param($Site);[pscustomobject]@{State='Running'}}
        Reject {Assert-SiteHostRetargetable $previous} 'A running verified task prevents retargeting'
        function Get-SiteTask {param($Site);[pscustomobject]@{State='Ready'}}
        function Get-SiteWebStatus {param($Url);'HTTP 302'}
        Reject {Assert-SiteHostRetargetable $previous} 'A responding old endpoint prevents uncertain retargeting'
        $previous.TaskName='';Reject {Assert-SiteHostRetargetable $previous} 'A direct host with hidden metadata cannot be retargeted'
    }
    'All '+$checks+' catalog checks passed. No real site catalog or host was changed.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($PSScriptRoot) -or [IO.Path]::GetFileName($resolved) -notmatch '^CatalogTest-[a-f0-9]{32}$'){throw 'Unexpected cleanup path'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
