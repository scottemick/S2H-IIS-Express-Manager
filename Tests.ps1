# SE 12-08-26 - Exercise host matching and failure paths with isolated fixtures and mock process/task calls. Never stop a real site.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'SiteFunctions.ps1')
$script:checks=0
function Assert-Check { param([bool]$Condition,[string]$Name); if (-not $Condition) { throw ('FAILED: ' + $Name) }; $script:checks++; 'PASS ' + $Name }
function Assert-Throws { param([scriptblock]$Code,[string]$Name); $threw=$false; try { & $Code | Out-Null } catch { $threw=$true }; Assert-Check $threw $Name }
$testOwner=[Security.Principal.WindowsIdentity]::GetCurrent().Name
$catalog=@(
    [pscustomobject]@{Id='sample-site';Name='Sample Site';Executable='C:\Program Files (x86)\IIS Express\iisexpress.exe';ConfigPath='C:\Sites\Sample\applicationhost.config';SiteName='SampleSite';Path='';Port='';Url='http://localhost:8088/';TaskName='';CanControl=$true},
    [pscustomobject]@{Id='task-site';Name='Task Site';Executable='C:\Program Files (x86)\IIS Express\iisexpress.exe';ConfigPath='C:\Sites\TaskSite\applicationhost.config';SiteName='TaskSite';Path='';Port='';Url='http://localhost:8089/';TaskName='Sample Task';CanControl=$true}
)
$site=$catalog | Where-Object Id -eq 'sample-site'
$process=[pscustomobject]@{ ExecutablePath=$site.Executable; CommandLine=('"' + $site.Executable + '" /config:"' + $site.ConfigPath + '" /site:SampleSite /systray:false'); ProcessId=24680; CreationDate=[datetime]'2026-12-08T12:00:00Z' }
Assert-Check (Test-SiteProcess $site $process) 'Exact executable, quoted config and site match'
& { $p=$process.PSObject.Copy(); $p.ExecutablePath='C:\Program Files\IIS Express\iisexpress.exe'; Assert-Check (-not (Test-SiteProcess $site $p)) 'x64 host never matches x86 registration' }
& { $p=$process.PSObject.Copy(); $p.CommandLine=$process.CommandLine.Replace('applicationhost.config','applicationhost.config.other'); Assert-Check (-not (Test-SiteProcess $site $p)) 'Configuration prefix does not match' }
& { $p=$process.PSObject.Copy(); $p.CommandLine=$process.CommandLine.Replace('/site:SampleSite','/site:SampleSiteOther'); Assert-Check (-not (Test-SiteProcess $site $p)) 'Site name prefix does not match' }
& { $p=$process.PSObject.Copy(); $p.CommandLine+=' /site:Other'; Assert-Check (-not (Test-SiteProcess $site $p)) 'Duplicate site arguments fail closed' }
& { $p=$process.PSObject.Copy(); $p.CommandLine+=' /config:"C:\Other.config"'; Assert-Check (-not (Test-SiteProcess $site $p)) 'Duplicate config arguments fail closed' }
& { $p=$process.PSObject.Copy(); $p.CommandLine=$process.CommandLine.Replace('/site:SampleSite','/siteid:72'); Assert-Check (-not (Test-SiteProcess $site $p)) 'Unregistered site-ID form fails closed' }
& { $p=$process.PSObject.Copy(); $p.CommandLine=$process.CommandLine.ToUpperInvariant(); Assert-Check (Test-SiteProcess $site $p) 'Windows path and site matching ignores case' }
& { $p=$process.PSObject.Copy(); $p.CommandLine+=' /path:E:\Other'; Assert-Check (-not (Test-SiteProcess $site $p)) 'Mixed config and path modes fail closed' }
$pathSite=[pscustomobject]@{ Executable='C:\Program Files (x86)\IIS Express\iisexpress.exe'; ConfigPath=''; Path='E:\Disposable\PathModeFixture'; Port=53923 }
$pathProcess=[pscustomobject]@{ ExecutablePath=$pathSite.Executable; CommandLine=('/path:"' + $pathSite.Path + '" /port:53923') }
Assert-Check (Test-SiteProcess $pathSite $pathProcess) 'Path and port registration matches exactly'
$pathProcess.CommandLine=$pathProcess.CommandLine.Replace('53923','539230')
Assert-Check (-not (Test-SiteProcess $pathSite $pathProcess)) 'Port prefix does not match'
$fixture=Join-Path $PSScriptRoot 'TestFixtures'
[void][IO.Directory]::CreateDirectory($fixture)
try {
    $config=Join-Path $fixture 'applicationhost.config'
    $xml='<configuration><system.applicationHost><sites><site name="Other"><application path="/"><virtualDirectory path="/" physicalPath="E:\Wrong"/></application></site><site name="SampleSite"><application path="/"><virtualDirectory path="/" physicalPath="E:\Correct"/></application><bindings><binding protocol="https" bindingInformation="*:5443:localhost"/></bindings></site><siteDefaults><logFile directory="E:\SiteLogs"/></siteDefaults></sites></system.applicationHost></configuration>'
    [IO.File]::WriteAllText($config,$xml)
    $fixtureSite=$site.PSObject.Copy(); $fixtureSite.ConfigPath=$config
    $read=Get-SiteConfiguration $fixtureSite
    Assert-Check ($read.Root -eq 'E:\Correct' -and $read.Logs -eq 'E:\SiteLogs') 'Read only the selected site root and inherited log directory'
    Assert-Check ($read.Bindings -eq 'https *:5443:localhost') 'Binding summary is selected-site specific'
    [IO.File]::WriteAllText($config,'<!DOCTYPE configuration [<!ENTITY x SYSTEM "file:///C:/Windows/win.ini">]><configuration/>')
    Assert-Throws { Get-SiteConfiguration $fixtureSite } 'Configuration DTDs are rejected'
    [IO.File]::WriteAllText((Join-Path $fixture 'duplicates.json'),'[{"Id":"same","Name":"One"},{"Id":"same","Name":"Two"}]')
    Assert-Throws { Read-SiteCatalog (Join-Path $fixture 'duplicates.json') } 'Duplicate catalog IDs are rejected'
} finally {
    Remove-Item -LiteralPath (Join-Path $fixture 'applicationhost.config'),(Join-Path $fixture 'duplicates.json') -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
}
& {
    $observe=$site.PSObject.Copy(); $observe.CanControl=$false
    function Start-Process { throw 'A real process must not be launched by tests.' }
    Assert-Throws { Invoke-SiteControl $observe 'Restart' } 'Observation-only control is rejected before host operations'
}
& {
    $script:terminated=$false
    function Get-CimInstance { $p=$process.PSObject.Copy(); $p.CreationDate=$p.CreationDate.AddSeconds(1); return $p }
    function Invoke-CimMethod { $script:terminated=$true }
    Assert-Throws { Stop-SiteExactProcess $site $process } 'PID reuse is rejected immediately before stop'
    Assert-Check (-not $script:terminated) 'PID reuse never calls termination'
}
& {
    $script:terminated=$false
    function Get-CimInstance { $p=$process.PSObject.Copy(); $p.CommandLine=$p.CommandLine.Replace('SampleSite','OtherSite'); return $p }
    function Invoke-CimMethod { $script:terminated=$true }
    Assert-Throws { Stop-SiteExactProcess $site $process } 'Changed command line is rejected immediately before stop'
    Assert-Check (-not $script:terminated) 'Changed identity never calls termination'
}
& {
    function Get-CimInstance { $process }
    function Invoke-CimMethod { [pscustomobject]@{ ReturnValue=0; Domain='OTHER'; User='owner' } }
    Assert-Throws { Stop-SiteExactProcess $site $process } 'Another Windows account cannot be stopped'
}
& {
    $script:launched=$false
    function Get-SiteConfiguration { @{ Root='E:\Fixture' } }
    function Test-Path { $true }
    function Get-SiteProcesses { @($process,$process) }
    function Start-Process { $script:launched=$true }
    Assert-Throws { Invoke-SiteControl $site 'Restart' } 'Duplicate running hosts reject control'
    Assert-Check (-not $script:launched) 'Duplicate hosts never start another process'
}
& {
    $script:launched=$false
    function Get-SiteConfiguration { @{ Root='E:\Fixture' } }
    function Test-Path { $true }
    function Get-SiteProcesses { @($process) }
    function Assert-SiteOwner { }
    function Get-SiteTask { $null }
    function Start-Process { $script:launched=$true }
    $message=Invoke-SiteControl $site 'Start'
    Assert-Check ($message -like 'Already running*' -and -not $script:launched) 'Start is idempotent for an existing registered host'
}
& {
    $script:launched=$false
    function Get-SiteConfiguration { @{ Root='E:\Fixture' } }
    function Test-Path { $true }
    function Get-SiteProcesses { @($process) }
    function Assert-SiteOwner { }
    function Get-SiteTask { $null }
    function Stop-SiteExactProcess { }
    function Wait-SiteStopped { throw 'Fixture stop timeout' }
    function Start-Process { $script:launched=$true }
    Assert-Throws { Invoke-SiteControl $site 'Restart' } 'Restart aborts when stop cannot be verified'
    Assert-Check (-not $script:launched) 'Stop timeout never starts a replacement'
}
& {
    function Get-CimInstance { @() }
    function Get-SiteConfiguration { @{ Root='E:\Fixture'; Logs=''; Bindings='' } }
    function Get-SiteWebStatus { 'HTTP 200' }
    $snapshot=@(Get-SiteSnapshot @($site))
    Assert-Check ($snapshot[0].Process -eq 'Stopped' -and -not $snapshot[0].CanControl) 'Responding endpoint without registered process disables control'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Get-ScheduledTask { [pscustomobject]@{ Actions=@([pscustomobject]@{ Execute='C:\Different.exe'; Arguments='' }); Principal=[pscustomobject]@{ UserId=$testOwner } } }
    Assert-Throws { Get-SiteTask $taskSite } 'Mismatched scheduled-task executable is rejected'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Get-ScheduledTask { [pscustomobject]@{ Actions=@([pscustomobject]@{ Execute=$taskSite.Executable; Arguments=('/config:"' + $taskSite.ConfigPath + '" /site:WrongSite') }); Principal=[pscustomobject]@{ UserId=$testOwner } } }
    Assert-Throws { Get-SiteTask $taskSite } 'Mismatched scheduled-task site is rejected'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Get-ScheduledTask { [pscustomobject]@{ Actions=@([pscustomobject]@{ Execute=$taskSite.Executable; Arguments=('/config:"' + $taskSite.ConfigPath + '" /site:TaskSite') }); Principal=[pscustomobject]@{ UserId='OTHER\owner' } } }
    Assert-Throws { Get-SiteTask $taskSite } 'Mismatched scheduled-task account is rejected'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Resolve-SiteAccountName { $testOwner }
    function Get-ScheduledTask { [pscustomobject]@{ Actions=@([pscustomobject]@{ Execute=$taskSite.Executable; Arguments=('/config:"' + $taskSite.ConfigPath + '" /site:TaskSite') }); Principal=[pscustomobject]@{ UserId='developer' } } }
    $resolved=Get-SiteTask $taskSite
    Assert-Check ($null -ne $resolved) 'Short task principal is accepted only after canonical account resolution'
}
& {
    function Resolve-SiteAccountName { 'OTHER\developer' }
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Get-ScheduledTask { [pscustomobject]@{ Actions=@([pscustomobject]@{ Execute=$taskSite.Executable; Arguments=('/config:"' + $taskSite.ConfigPath + '" /site:TaskSite') }); Principal=[pscustomobject]@{ UserId='developer' } } }
    Assert-Throws { Get-SiteTask $taskSite } 'Same short username in another account remains rejected'
}
& {
    $p=[pscustomobject]@{ CommandLine='/userhome:"E:\CustomIisHome"' }
    $resolved=Expand-SiteHostPath '%IIS_USER_HOME%\Logs' $site $p
    Assert-Check ($resolved -eq 'E:\CustomIisHome\Logs') 'IIS-only log variable honors exact process userhome override'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    $script:taskFixtureRunning=$true; $script:taskCalls=@(); $script:directStart=$false
    function Get-SiteConfiguration { @{ Root='E:\Fixture' } }
    function Test-Path { $true }
    function Assert-SiteOwner { }
    function Get-SiteProcesses { if ($script:taskFixtureRunning) { @($process) } else { @() } }
    function Get-SiteTask { [pscustomobject]@{ TaskName='Sample Task' } }
    function Get-ScheduledTask { [pscustomobject]@{ State=if ($script:taskFixtureRunning) { 'Running' } else { 'Ready' } } }
    function Stop-ScheduledTask { param($InputObject); $script:taskCalls+=('Stop:' + $InputObject.TaskName); $script:taskFixtureRunning=$false }
    function Start-ScheduledTask { param($InputObject); $script:taskCalls+=('Start:' + $InputObject.TaskName); $script:taskFixtureRunning=$true }
    function Start-Process { $script:directStart=$true }
    Invoke-SiteControl $taskSite 'Restart' | Out-Null
    Assert-Check (($script:taskCalls -join ',') -eq 'Stop:Sample Task,Start:Sample Task') 'Task-backed restart stops and starts only its verified task'
    Assert-Check (-not $script:directStart) 'Task-backed restart never launches an unmanaged direct process'
}
& {
    function Get-CimInstance { [pscustomobject]@{ ProcessId=123; ExecutablePath=$null; CommandLine=$null } }
    function Get-SiteConfiguration { @{ Root='E:\Fixture'; Logs=''; Bindings='' } }
    function Get-SiteWebStatus { 'HTTP 302' }
    $row=@(Get-SiteSnapshot @($site))[0]
    Assert-Check ($row.Process -eq 'Unverified' -and -not $row.CanControl) 'Hidden process metadata is never reported as a confirmed stop'
    Assert-Check ($row.Web -eq 'HTTP 302') 'Endpoint response remains separate when process visibility is incomplete'
    Assert-Throws { Wait-SiteStopped $site } 'Hidden process metadata cannot falsely confirm stop completion'
}
& {
    $script:visibilityLaunch=$false
    function Get-CimInstance { [pscustomobject]@{ ProcessId=123; ExecutablePath=$null; CommandLine=$null } }
    function Get-SiteConfiguration { @{ Root='E:\Fixture' } }
    function Test-Path { $true }
    function Start-Process { $script:visibilityLaunch=$true }
    Assert-Throws { Invoke-SiteControl $site 'Start' } 'Start refuses to infer absence from inaccessible processes'
    Assert-Check (-not $script:visibilityLaunch) 'Incomplete inspection never launches a potential duplicate'
}
& {
    $taskSite=$catalog | Where-Object Id -eq 'task-site'
    function Get-CimInstance { @() }
    function Get-SiteConfiguration { @{ Root='E:\Fixture'; Logs=''; Bindings='' } }
    function Get-SiteWebStatus { 'HTTP 302' }
    function Get-SiteTask { [pscustomobject]@{State='Running'} }
    $row=@(Get-SiteSnapshot @($taskSite))[0]
    Assert-Check ($row.Process -eq 'Running' -and $row.TaskState -eq 'Running' -and $row.CanControl -and $row.Detail -like '*scheduled task*') 'Verified running task remains Running when Windows hides its process details'
}
& {
    $taskSite=$catalog|Where-Object Id -eq 'task-site'
    $script:taskFallbackCalls=@();$script:taskFallbackRunning=$true
    function Get-SiteTask {[pscustomobject]@{TaskName=$taskSite.TaskName;State=if($script:taskFallbackRunning){'Running'}else{'Ready'}}}
    function Stop-ScheduledTask {param($InputObject);$script:taskFallbackCalls+=('Stop:'+$InputObject.TaskName);$script:taskFallbackRunning=$false}
    function Start-ScheduledTask {param($InputObject);$script:taskFallbackCalls+=('Start:'+$InputObject.TaskName);$script:taskFallbackRunning=$true}
    function Get-SiteWebStatus {'Unavailable (ConnectFailure)'}
    function Start-Sleep {}
    $message=Invoke-SiteTaskControl $taskSite 'Start'
    Assert-Check ($message -like '*already running*' -and $script:taskFallbackCalls.Count -eq 0) 'Task visibility fallback keeps Start idempotent'
    Invoke-SiteTaskControl $taskSite 'Restart'|Out-Null
    Assert-Check (($script:taskFallbackCalls -join ',') -eq ('Stop:'+$taskSite.TaskName+',Start:'+$taskSite.TaskName)) 'Task fallback restart uses only its verified scheduled task'
}
& {
    $taskSite=$catalog|Where-Object Id -eq 'task-site'
    $script:fallbackStarted=$false
    function Get-SiteTask {[pscustomobject]@{TaskName=$taskSite.TaskName;State='Ready'}}
    function Start-ScheduledTask {$script:fallbackStarted=$true}
    function Get-SiteWebStatus {'HTTP 200'}
    function Start-Sleep {throw 'Fixture bounded listener wait'}
    Assert-Throws {Invoke-SiteTaskControl $taskSite 'Start'} 'Task fallback refuses another responding listener'
    Assert-Check (-not $script:fallbackStarted) 'Task fallback never starts a duplicate responding endpoint'
}
& {
    $taskSite=$catalog|Where-Object Id -eq 'task-site'
    $script:partialRunning=$true;$script:partialCalls=@()
    function Get-SiteConfiguration {@{Root='E:\Fixture'}}
    function Test-Path {$true}
    function Assert-SiteOwner {}
    function Get-SiteProcesses {
        if($script:partialRunning){return $process}
        $visibility=New-Object InvalidOperationException('Other processes are hidden');$visibility.Data['S2H.ProcessVisibility']=$true;throw $visibility
    }
    function Get-SiteTask {[pscustomobject]@{TaskName=$taskSite.TaskName;State=if($script:partialRunning){'Running'}else{'Ready'}}}
    function Stop-ScheduledTask {param($InputObject);$script:partialCalls+=@('Stop');$script:partialRunning=$false}
    function Start-ScheduledTask {param($InputObject);$script:partialCalls+=@('Start');$script:partialRunning=$true}
    function Get-SiteWebStatus {'Unavailable (ConnectFailure)'}
    Invoke-SiteControl $taskSite 'Stop'|Out-Null
    Assert-Check (-not $script:partialRunning -and ($script:partialCalls -join ',') -eq 'Stop') 'A visible task host can stop once when unrelated process metadata becomes hidden afterward'
    $script:partialRunning=$true;$script:partialCalls=@()
    Invoke-SiteControl $taskSite 'Restart'|Out-Null
    Assert-Check ($script:partialRunning -and ($script:partialCalls -join ',') -eq 'Stop,Start') 'Partial visibility during restart does not repeat Stop or start a duplicate'
}
"All $script:checks checks passed. No real host controls were invoked."
