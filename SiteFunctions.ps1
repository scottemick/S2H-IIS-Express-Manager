# SE 12-08-26 - Match only the registered host. A similar name, port, or PID alone never grants control.
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
function New-SiteManagerMutex {
    # SE 12-08-26 - Use the owning account SID, not a single logon-session SID, so normal and remote sessions can share the lock.
    $security=New-Object Security.AccessControl.MutexSecurity
    $security.SetAccessRuleProtection($true,$false)
    foreach($sid in @([Security.Principal.WindowsIdentity]::GetCurrent().User,(New-Object Security.Principal.SecurityIdentifier('S-1-5-18')),(New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))){
        $rule=New-Object Security.AccessControl.MutexAccessRule($sid,[Security.AccessControl.MutexRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)
        $security.AddAccessRule($rule)
    }
    $created=$false
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$key=([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($PSScriptRoot.ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$hash.Dispose()}
    return New-Object Threading.Mutex($false,('Global\S2HIisExpressManagerActions-'+$key),[ref]$created,$security)
}
function Get-SiteArgument {
    param([string]$CommandLine,[string]$Name)
    $pattern = '(?i)(?<!\S)/' + [regex]::Escape($Name) + ':(?:"([^"]*)"|(\S+))(?=\s|$)'
    $found = [regex]::Matches($CommandLine,$pattern)
    if ($found.Count -gt 1) { throw "Ambiguous /$Name argument." }
    if ($found.Count -eq 0) { return $null }
    if ($found[0].Groups[1].Success) { return $found[0].Groups[1].Value }
    return $found[0].Groups[2].Value
}
function Test-SitePathEqual {
    param([string]$Left,[string]$Right)
    if (-not $Left -or -not $Right) { return $false }
    return [string]::Equals([IO.Path]::GetFullPath($Left),[IO.Path]::GetFullPath($Right),[StringComparison]::OrdinalIgnoreCase)
}
function Test-SiteProcess {
    param($Site,$Process)
    try {
        if (-not (Test-SitePathEqual $Site.Executable $Process.ExecutablePath)) { return $false }
        if ($Site.ConfigPath) {
            return (Test-SitePathEqual $Site.ConfigPath (Get-SiteArgument $Process.CommandLine 'config')) -and
                [string]::Equals($Site.SiteName,(Get-SiteArgument $Process.CommandLine 'site'),[StringComparison]::OrdinalIgnoreCase) -and
                -not (Get-SiteArgument $Process.CommandLine 'path') -and -not (Get-SiteArgument $Process.CommandLine 'siteid')
        }
        return (Test-SitePathEqual $Site.Path (Get-SiteArgument $Process.CommandLine 'path')) -and
            [string]::Equals([string]$Site.Port,(Get-SiteArgument $Process.CommandLine 'port'),[StringComparison]::Ordinal) -and
            -not (Get-SiteArgument $Process.CommandLine 'config')
    } catch { return $false }
}
function Get-SiteProcesses {
    param($Site)
    $processes=@(Get-CimInstance Win32_Process -Filter "Name = 'iisexpress.exe'")
    $matching=@($processes | Where-Object { Test-SiteProcess $Site $_ })
    # SE 12-08-26 - Hidden metadata is not proof that a host is absent. Refuse duplicate starts and unverified stop completion.
    if($matching.Count -eq 0 -and @($processes | Where-Object { -not $_.ExecutablePath -or -not $_.CommandLine }).Count){$visibilityError=New-Object InvalidOperationException('Windows hid IIS Express process details. The host state cannot be verified; no replacement process will be started.');$visibilityError.Data['S2H.ProcessVisibility']=$true;throw $visibilityError}
    $matching
}
function Expand-SiteHostPath {
    param([string]$Value,$Site,$Process=$null)
    $expanded=[Environment]::ExpandEnvironmentVariables($Value)
    if ($expanded -match '(?i)%IIS_USER_HOME%') {
        $iisHome=if ($null -ne $Process) { Get-SiteArgument $Process.CommandLine 'userhome' } else { $null }
        if (-not $iisHome) {
            $view=if ($Site.Executable -like '* (x86)\*') { [Microsoft.Win32.RegistryView]::Registry32 } else { [Microsoft.Win32.RegistryView]::Registry64 }
            $baseKey=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,$view)
            try { $key=$baseKey.OpenSubKey('Software\Microsoft\IISExpress'); if ($null -ne $key) { try { $iisHome=$key.GetValue('CustomUserHome') } finally { $key.Dispose() } } } finally { $baseKey.Dispose() }
        }
        if (-not $iisHome) { $iisHome=Join-Path $env:USERPROFILE 'Documents\IISExpress' }
        $expanded=[regex]::Replace($expanded,'(?i)%IIS_USER_HOME%',{ param($match) $iisHome })
    }
    if ($expanded -match '%[^%]+%') { throw 'A hosting path contains an unresolved environment variable.' }
    return $expanded
}
function Get-SiteConfiguration {
    param($Site,$Process=$null)
    if (-not $Site.ConfigPath) { return @{ Root=$Site.Path; Logs=''; Bindings='' } }
    $settings = New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create($Site.ConfigPath,$settings)
    try { $xml = New-Object Xml.XmlDocument; $xml.XmlResolver = $null; $xml.Load($reader) } finally { $reader.Dispose() }
    $selected = @($xml.SelectNodes('/configuration/system.applicationHost/sites/site') | Where-Object { $_.GetAttribute('name') -eq $Site.SiteName })
    if ($selected.Count -ne 1) { throw 'The selected site is missing or duplicated in its configuration.' }
    $root = $selected[0].SelectSingleNode('application[@path="/"]/virtualDirectory[@path="/"]')
    if ($null -eq $root) { throw 'The selected site has no root virtual directory.' }
    $log = $selected[0].SelectSingleNode('logFile')
    if ($null -eq $log -or -not $log.GetAttribute('directory')) { $log = $xml.SelectSingleNode('/configuration/system.applicationHost/sites/siteDefaults/logFile') }
    $logPath = if ($null -ne $log) { Expand-SiteHostPath $log.GetAttribute('directory') $Site $Process } else { '' }
    $siteLog=if ($logPath) { Join-Path $logPath ('W3SVC' + $selected[0].GetAttribute('id')) } else { '' }
    if ($siteLog -and (Test-Path -LiteralPath $siteLog -PathType Container)) { $logPath=$siteLog }
    return @{ Root=(Expand-SiteHostPath $root.GetAttribute('physicalPath') $Site $Process); Logs=$logPath; Bindings=(@($selected[0].SelectNodes('bindings/binding') | ForEach-Object { $_.GetAttribute('protocol') + ' ' + $_.GetAttribute('bindingInformation') }) -join ', ') }
}
function Resolve-SiteAccountName {
    param([string]$Name)
    if ($Name -match '^S-1-') { $account=New-Object Security.Principal.SecurityIdentifier($Name) } else { $account=New-Object Security.Principal.NTAccount($Name); $account=$account.Translate([Security.Principal.SecurityIdentifier]) }
    return $account.Translate([Security.Principal.NTAccount]).Value
}
function Get-SiteTask {
    param($Site)
    if (-not $Site.TaskName) { return $null }
    $task = Get-ScheduledTask -TaskName $Site.TaskName -TaskPath '\'
    $actions = @($task.Actions)
    if ($actions.Count -ne 1 -or -not (Test-SitePathEqual $actions[0].Execute $Site.Executable)) { throw 'Scheduled task action does not match the registered executable.' }
    $actionProcess = [pscustomobject]@{ ExecutablePath=$actions[0].Execute; CommandLine=$actions[0].Arguments }
    if (-not (Test-SiteProcess $Site $actionProcess)) { throw 'Scheduled task arguments do not match the registered site.' }
    $expectedOwner=[Security.Principal.WindowsIdentity]::GetCurrent().Name
    if ($task.Principal.UserId -ine $expectedOwner) {
        # SE 12-08-26 - Scheduler can return a SID instead of a name; resolve it without accepting another principal.
        try { $owner = Resolve-SiteAccountName $task.Principal.UserId } catch { $owner = '' }
        if ($owner -ine $expectedOwner) { throw 'Scheduled task belongs to a different Windows account.' }
    }
    return $task
}
function Assert-SiteOwner {
    param($Process)
    $owner = Invoke-CimMethod -InputObject $Process -MethodName GetOwner
    if ($owner.ReturnValue -ne 0 -or ($owner.Domain + '\' + $owner.User) -ine [Security.Principal.WindowsIdentity]::GetCurrent().Name) { throw 'The matching process belongs to another account or its owner cannot be verified.' }
}
function Stop-SiteExactProcess {
    param($Site,$Process)
    # SE 12-08-26 - Re-read identity and creation time immediately before termination to reject PID reuse.
    $fresh = Get-CimInstance Win32_Process -Filter ('ProcessId = ' + [uint32]$Process.ProcessId)
    if ($null -eq $fresh) { return }
    if (-not (Test-SiteProcess $Site $fresh) -or $fresh.CreationDate -ne $Process.CreationDate) { throw 'Process identity changed; nothing was stopped.' }
    Assert-SiteOwner $fresh
    $result = Invoke-CimMethod -InputObject $fresh -MethodName Terminate
    if ($result.ReturnValue -ne 0) { throw ('Site process termination failed: ' + $result.ReturnValue) }
}
function Wait-SiteStopped {
    param($Site)
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        if (@(Get-SiteProcesses $Site).Count -eq 0) { return }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'The site did not stop within 15 seconds. No replacement process was started.'
}
function Invoke-SiteControl {
    param($Site,[ValidateSet('Start','Stop','Restart')][string]$Action)
    if (-not $Site.CanControl) { throw 'This site is observation-only.' }
    if (-not $Site.ConfigPath -or -not $Site.SiteName) { throw 'Site hosting is not configured.' }
    $config = Get-SiteConfiguration $Site
    if (-not (Test-Path -LiteralPath $config.Root -PathType Container)) { throw 'The active serving root is missing.' }
    if (-not (Test-Path -LiteralPath $Site.Executable -PathType Leaf)) { throw 'The registered IIS Express executable is missing.' }
    $task = Get-SiteTask $Site
    # SE 12-08-26 - A verified direct-executable scheduled task is an authoritative lifecycle target even when Windows hides its process arguments.
    try{$processes = @(Get-SiteProcesses $Site)}catch{if($null -ne $task -and $_.Exception.Data.Contains('S2H.ProcessVisibility')){return Invoke-SiteTaskControl $Site $Action};throw}
    if ($processes.Count -gt 1) { throw 'More than one process matches this site. Inspect it before making changes.' }
    foreach ($process in $processes) { Assert-SiteOwner $process }
    if ($Action -eq 'Start' -and $processes.Count -eq 1) { return 'Already running; no duplicate was started.' }
    if ($Action -in @('Stop','Restart')) {
        if ($null -ne $task) {
            Stop-ScheduledTask -InputObject $task
        } else {
            foreach ($process in $processes) { Stop-SiteExactProcess $Site $process }
        }
        try{Wait-SiteStopped $Site}catch{
            # SE 12-08-26 - After the visible host exits, unrelated hidden processes can make CIM inconclusive. Finish against the exact task without issuing another stop.
            if($null -ne $task -and $_.Exception.Data.Contains('S2H.ProcessVisibility')){return Invoke-SiteTaskControl $Site $Action -StopAlreadyRequested}
            throw
        }
        if ($null -ne $task) {
            $deadline = [DateTime]::UtcNow.AddSeconds(10)
            while ((Get-ScheduledTask -TaskName $Site.TaskName -TaskPath '\').State -eq 'Running') {
                if ([DateTime]::UtcNow -gt $deadline) { throw 'The scheduled task is still running; restart was cancelled.' }
                Start-Sleep -Milliseconds 250
            }
        }
    }
    if ($Action -in @('Start','Restart')) {
        if (@(Get-SiteProcesses $Site).Count -gt 0) { throw 'A matching process appeared; no duplicate was started.' }
        if ($null -ne $task) {
            if ((Get-ScheduledTask -TaskName $Site.TaskName -TaskPath '\').State -eq 'Running') { throw 'The scheduled task is already starting. Refresh before trying again.' }
            Start-ScheduledTask -InputObject $task
        } else {
            $args = '/config:"' + $Site.ConfigPath + '" /site:"' + $Site.SiteName + '" /systray:false'
            Start-Process -FilePath $Site.Executable -ArgumentList $args -WindowStyle Hidden -WorkingDirectory (Split-Path -Parent $Site.ConfigPath) | Out-Null
        }
        $deadline = [DateTime]::UtcNow.AddSeconds(15)
        do {
            $started = @(Get-SiteProcesses $Site)
            if ($started.Count -gt 1) { throw 'Multiple matching processes appeared. Inspect the site.' }
            if ($started.Count -eq 1) {
                Assert-SiteOwner $started[0]
                Start-Sleep -Milliseconds 600
                if (@(Get-SiteProcesses $Site).Count -eq 1) { return 'Site process is running. Check the separate web response and application workflow.' }
            }
            Start-Sleep -Milliseconds 250
        } while ([DateTime]::UtcNow -lt $deadline)
        throw 'No stable matching process appeared within 15 seconds. Inspect task history and site logs before retrying.'
    }
    return 'Site process stopped.'
}
function Invoke-SiteTaskControl {
    param($Site,[ValidateSet('Start','Stop','Restart')][string]$Action,[switch]$StopAlreadyRequested)
    $task=Get-SiteTask $Site
    if($null -eq $task){throw 'The selected site has no verified scheduled task.'}
    if($Action -eq 'Start' -and [string]$task.State -in @('Running','Queued')){return 'The verified site task is already running or starting; no duplicate was started.'}
    if($Action -in @('Stop','Restart')){
        if(-not $StopAlreadyRequested){Stop-ScheduledTask -InputObject $task}
        $deadline=[datetime]::UtcNow.AddSeconds(15)
        do{
            $task=Get-SiteTask $Site
            if([string]$task.State -notin @('Running','Queued')){break}
            if([datetime]::UtcNow -gt $deadline){throw 'The selected task did not stop. No replacement task was started.'}
            Start-Sleep -Milliseconds 250
        }while($true)
        if($Action -eq 'Stop'){return 'The verified site task stopped. Refresh checks the separate endpoint response.'}
    }
    $deadline=[datetime]::UtcNow.AddSeconds(8)
    while((Get-SiteWebStatus $Site.Url) -like 'HTTP *'){
        if([datetime]::UtcNow -gt $deadline){throw 'The task is stopped but its endpoint still responds. No replacement was started; inspect the remaining listener.'}
        Start-Sleep -Milliseconds 250
    }
    $task=Get-SiteTask $Site
    if([string]$task.State -in @('Running','Queued')){throw 'The selected task started concurrently. No duplicate was requested.'}
    Start-ScheduledTask -InputObject $task
    $deadline=[datetime]::UtcNow.AddSeconds(15)
    do{
        $task=Get-SiteTask $Site
        if([string]$task.State -eq 'Running'){
            Start-Sleep -Milliseconds 600
            if([string](Get-SiteTask $Site).State -eq 'Running'){return 'The verified site task is running. Check the separate web response and application workflow.'}
        }
        Start-Sleep -Milliseconds 250
    }while([datetime]::UtcNow -lt $deadline)
    throw 'The selected task did not remain running. Inspect its last result and site logs before retrying.'
}
function Get-SiteWebStatus {
    param([string]$Url)
    if (-not $Url) { return 'Not configured' }
    $response = $null
    try {
        $request = [Net.HttpWebRequest]::Create($Url)
        $request.Method = 'GET'; $request.AllowAutoRedirect = $false
        $request.Timeout = 2000; $request.ReadWriteTimeout = 2000; $request.Proxy = $null
        $request.UserAgent = 'S2HIisExpressManager/1.0'
        $response = $request.GetResponse()
        return 'HTTP ' + [int]$response.StatusCode
    } catch [Net.WebException] {
        if ($null -ne $_.Exception.Response) { $response = $_.Exception.Response; return 'HTTP ' + [int]$response.StatusCode }
        return 'Unavailable (' + $_.Exception.Status + ')'
    } finally { if ($null -ne $response) { $response.Close() } }
}
function Get-SiteSnapshot {
    param([object[]]$Catalog)
    $allProcesses = @(Get-CimInstance Win32_Process -Filter "Name = 'iisexpress.exe'")
    foreach ($site in $Catalog) {
        $row = [ordered]@{ Id=$site.Id; Name=$site.Name; CanControl=[bool]$site.CanControl; Process='Not configured'; Web='Not checked'; Pid=''; Root=''; Config=$site.ConfigPath; Url=$site.Url; Logs=''; Task=$site.TaskName; TaskState=''; Bindings=''; Detail=''; Architecture=if ($site.Executable -like '* (x86)\*') { 'x86' } elseif ($site.Executable) { 'x64' } else { '' } }
        try {
            if ($site.ConfigPath -or $site.Path) {
                $matching = @($allProcesses | Where-Object { Test-SiteProcess $site $_ })
                $hidden = @($allProcesses | Where-Object { -not $_.ExecutablePath -or -not $_.CommandLine })
                $row.Process = if ($matching.Count -eq 0) { 'Stopped' } elseif ($matching.Count -eq 1) { 'Running' } else { 'Conflict' }
                $row.Pid = (@($matching | ForEach-Object { $_.ProcessId }) -join ', ')
                $selectedProcess=if ($matching.Count -eq 1) { $matching[0] } else { $null }
                $config = Get-SiteConfiguration $site $selectedProcess
                $row.Root = $config.Root; $row.Logs = $config.Logs; $row.Bindings = $config.Bindings
                if ($site.TaskName) { $task = Get-SiteTask $site; $row.TaskState = [string]$task.State }
                $row.Web = Get-SiteWebStatus $site.Url
                if($matching.Count -eq 0 -and $site.TaskName -and $row.TaskState -eq 'Running'){$row.Process='Running';$row.Detail='Running state verified through the exact scheduled task. Windows hides its process details in this logon session.'}
                elseif($matching.Count -eq 0 -and $site.TaskName -and $row.TaskState -eq 'Queued'){$row.Process='Starting';$row.CanControl=$false;$row.Detail='The verified scheduled task is queued to start.'}
                elseif($matching.Count -eq 0 -and $hidden.Count -gt 0 -and -not $site.TaskName){$row.Process='Unverified';$row.CanControl=$false;$row.Detail='Windows did not expose process details. This is not a confirmed stop.'}
                if ($row.Process -eq 'Stopped' -and $row.Web -like 'HTTP *') { $row.Detail = 'Endpoint responds without the registered process. Inspect its listener before starting.'; $row.CanControl = $false }
                if ($matching.Count -gt 1) { $row.CanControl = $false; $row.Detail = 'Multiple matching processes; controls disabled.' }
            }
        } catch { $row.Process = 'Check failed'; $row.CanControl = $false; $row.Detail = $_.Exception.Message }
        [pscustomobject]$row
    }
}
function Read-SiteCatalog {
    param([string]$Path)
    # SE 12-08-26 - Fill optional properties explicitly so strict mode catches mistakes in host logic.
    $ids = @{}
    $items = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $Path -Raw -Encoding UTF8)
    foreach ($item in $items) {
        if ($item.Id -notmatch '^[a-z0-9-]+$' -or $ids.ContainsKey($item.Id)) { throw 'Invalid or duplicate catalog ID.' }
        $ids[$item.Id] = $true
        foreach ($name in @('ConfigPath','SiteName','Executable','Path','Port','Url','TaskName')) { if (-not $item.PSObject.Properties[$name]) { Add-Member -InputObject $item -NotePropertyName $name -NotePropertyValue '' } }
        if (-not $item.PSObject.Properties['CanControl']) { Add-Member -InputObject $item -NotePropertyName CanControl -NotePropertyValue $false }
        if ($item.Url -and $item.Url -notmatch '^https?://[^\s]+$') { throw 'Invalid site URL.' }
        $item
    }
}
