# SE 12-08-26 - Reuse the approved DCOM route. An uncertain request stays pending across app restarts; never blindly retry it.
[CmdletBinding()]
param([ValidateSet('Refresh','Start','Stop','Restart','AddSite','EditSite','RemoveSite','CreateSite')][string]$Action='Refresh',[string]$SiteId='', [string]$StateDirectory='', [string]$PayloadPath='')
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object Text.UTF8Encoding($false)
$target=$env:COMPUTERNAME
$guard=$null; $held=$false; $session=$null
function Write-ClientResult { param($Value); [Console]::Out.WriteLine(($Value | ConvertTo-Json -Depth 8 -Compress)) }
try {
    . (Join-Path $PSScriptRoot 'ManagerSettings.ps1')
    $settings=Get-ManagerSettings $PSScriptRoot
    $target=$settings.TargetHost;$serverRoot=$settings.ServerDirectory;$accessRoot=$settings.AccessDirectory;$isLocal=$settings.IsLocal
    $stateRoot=if($StateDirectory){[IO.Path]::GetFullPath($StateDirectory)}else{Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('S2HIisExpressManager\'+$settings.InstanceKey)}
    $pendingPath=Join-Path $stateRoot 'Pending.json'
    if ($SiteId -and $SiteId -notmatch '^[a-z0-9-]+$') { throw 'Invalid site ID.' }
    [void][IO.Directory]::CreateDirectory($stateRoot)
    $guard=New-Object Threading.Mutex($false,('Local\S2HIisExpressManagerClient-'+$settings.InstanceKey))
    try { $held=$guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
    if (-not $held) { throw 'Another manager client is working. Wait for it to finish.' }
    if (Test-Path -LiteralPath $pendingPath) {
        $pending=Get-Content -LiteralPath $pendingPath -Raw | ConvertFrom-Json
        if ($pending.Id -notmatch '^[a-f0-9]{32}$') { throw 'Invalid pending-request record. Inspect the local manager state.' }
        $previous=Join-Path $accessRoot ('Requests\' + $pending.Id + '.json')
        if (-not (Test-Path -LiteralPath $previous)) { throw ('The previous ' + $pending.Action + ' request has no completion receipt yet. No new command was sent. Request: ' + $pending.Id + '. Inspect the target computer before retrying; closing the app does not cancel server work.') }
        $completed=Get-Content -LiteralPath $previous -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $completed.Complete) { throw 'The previous receipt is incomplete. No new command was sent.' }
        Remove-Item -LiteralPath $pendingPath
        $completed.Message='Previous ' + $pending.Action + ' request completed: ' + $completed.Message + ' Refresh again for current status. No new command was sent.'
        Add-Member -InputObject $completed -NotePropertyName Reconciled -NotePropertyValue $true -Force
        Write-ClientResult $completed
        exit 0
    }
    if (-not (Test-Path -LiteralPath (Join-Path $accessRoot 'Worker.ps1'))) { throw 'The target manager files are unavailable. Check the installation and network access.' }
    $requestRoot=Join-Path $accessRoot 'Requests'
    [void][IO.Directory]::CreateDirectory($requestRoot)
    $id=[Guid]::NewGuid().ToString('N')
    $resultAccess=Join-Path $requestRoot ($id + '.json')
    $resultLocal=Join-Path $serverRoot ('Requests\' + $id + '.json')
    if($Action -ne 'Refresh'){
        if($PayloadPath){
            if(-not(Test-Path -LiteralPath $PayloadPath -PathType Leaf) -or (Get-Item -LiteralPath $PayloadPath).Length -gt 65536){throw 'Request details are missing or too large.'}
            $payloadJson=[IO.File]::ReadAllText($PayloadPath)
        }elseif($Action -in @('Start','Stop','Restart')){
            $payloadJson=@{ExpectedRevision=(Get-FileHash -LiteralPath (Join-Path $accessRoot 'sites.json') -Algorithm SHA256).Hash}|ConvertTo-Json
        }else{throw 'Site edit details are missing.'}
        $null=$payloadJson|ConvertFrom-Json
        [IO.File]::WriteAllText((Join-Path $requestRoot ($id+'.input.json')),$payloadJson,(New-Object Text.UTF8Encoding($false)))
    }
    $powerShell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments='-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File "' + $serverRoot + '\Worker.ps1" -Action ' + $Action + ' -ResultPath "' + $resultLocal + '"'
    if ($SiteId) { $arguments+=' -SiteId ' + $SiteId }
    $record=[ordered]@{ Id=$id; Action=$Action; SiteId=$SiteId; StartedUtc=[DateTime]::UtcNow.ToString('o') } | ConvertTo-Json
    [IO.File]::WriteAllText($pendingPath + '.tmp',$record,(New-Object Text.UTF8Encoding($false)))
    [IO.File]::Move($pendingPath + '.tmp',$pendingPath)
    # SE 12-08-26 - Local installs need no remote-management service. Remote requests use existing Windows DCOM authentication.
    if($isLocal){
        $startInfo=New-Object Diagnostics.ProcessStartInfo
        $startInfo.FileName=$powerShell;$startInfo.Arguments=$arguments;$startInfo.UseShellExecute=$false;$startInfo.CreateNoWindow=$true
        try {$worker=[Diagnostics.Process]::Start($startInfo);if($null -eq $worker){throw 'Worker process was not created.'};$worker.Dispose()}
        catch {Remove-Item -LiteralPath $pendingPath;throw}
    }else{
        $session=New-CimSession -ComputerName $target -SessionOption (New-CimSessionOption -Protocol Dcom) -OperationTimeoutSec 12
        $startup=New-CimInstance -CimClass (Get-CimClass -CimSession $session -ClassName Win32_ProcessStartup) -ClientOnly -Property @{ShowWindow=[uint16]0}
        $launch=Invoke-CimMethod -CimSession $session -ClassName Win32_Process -MethodName Create -Arguments @{CommandLine=('"'+$powerShell+'" '+$arguments);ProcessStartupInformation=$startup}
        if($launch.ReturnValue -ne 0){Remove-Item -LiteralPath $pendingPath;throw ('The target rejected the worker launch. Native return code: '+$launch.ReturnValue)}
    }
    $deadline=[DateTime]::UtcNow.AddSeconds(60)
    while ([DateTime]::UtcNow -lt $deadline) {
        if (Test-Path -LiteralPath $resultAccess) {
            $result=Get-Content -LiteralPath $resultAccess -Raw -Encoding UTF8 | ConvertFrom-Json
            if (-not $result.Complete) { throw 'Worker receipt is incomplete.' }
            Remove-Item -LiteralPath $pendingPath
            Write-ClientResult $result
            exit 0
        }
        Start-Sleep -Milliseconds 300
    }
    throw ('Request ' + $id + ' has not completed within 60 seconds. Its outcome is pending; no automatic retry will be sent. Refresh later to read its receipt.')
} catch {
    Write-ClientResult ([ordered]@{ Ok=$false; Complete=$false; Message=$_.Exception.Message; Sites=@(); Host=$target; Identity=''; CheckedUtc=[DateTime]::UtcNow.ToString('o') })
    exit 1
} finally {
    if ($null -ne $session) { Remove-CimSession -CimSession $session }
    if ($held) { $guard.ReleaseMutex() }; if ($null -ne $guard) { $guard.Dispose() }
}
