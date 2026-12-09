# SE 12-08-26 - Catalog edits are serialized by the worker. They never start/stop hosts or edit existing application/configuration files.
Set-StrictMode -Version 2
function Get-SiteCatalogRevision {
    param([string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Read-SiteCatalogState {
    param([string]$Path)
    for($attempt=0;$attempt -lt 3;$attempt++){
        $revision=Get-SiteCatalogRevision $Path;$items=@(Read-SiteCatalog $Path)
        if((Get-SiteCatalogRevision $Path) -ceq $revision){return [pscustomobject]@{Items=$items;Revision=$revision}}
    }
    throw 'The site list is changing. Wait a moment and refresh.'
}
function Assert-CatalogText {
    param([string]$Value,[string]$Label,[int]$Maximum=512,[switch]$Required)
    if(($Required -and [string]::IsNullOrWhiteSpace($Value)) -or $Value.Length -gt $Maximum -or $Value -match '[\x00-\x1f\x7f"`]'){throw ('Invalid '+$Label+'.')}
}
function Assert-LocalSitePath {
    param([string]$Value,[string]$Label)
    Assert-CatalogText $Value $Label 1024 -Required
    if($Value -notmatch '^[a-zA-Z]:\\' -or $Value.Substring(2).Contains(':') -or $Value -match '%|\*|\?'){throw ($Label+' must be an absolute drive path on the target computer, such as C:\Sites\Example.')}
    [IO.Path]::GetFullPath($Value)
}
function ConvertTo-SiteDefinition {
    param($Value)
    if($null -eq $Value){throw 'Site details are missing.'}
    $record=[ordered]@{}
    foreach($field in @('Id','Name','ConfigPath','SiteName','Executable','Path','Port','Url','TaskName')){
        $property=$Value.PSObject.Properties[$field]
        $record[$field]=if($null -eq $property -or $null -eq $property.Value){''}else{([string]$property.Value).Trim()}
        Assert-CatalogText $record[$field] $field 1024
    }
    if($null -eq $Value.PSObject.Properties['CanControl'] -or $Value.CanControl -isnot [bool]){throw 'CanControl must be true or false.'}
    $record.CanControl=$Value.CanControl
    if($record.Id -cnotmatch '^[a-z0-9][a-z0-9-]{0,63}$'){throw 'Site ID must contain lowercase letters, numbers and hyphens (maximum 64).'}
    Assert-CatalogText $record.Name 'display name' 100 -Required
    Assert-CatalogText $record.SiteName 'IIS site name' 100
    Assert-CatalogText $record.TaskName 'scheduled task name' 200
    if($record.TaskName -match '[\\/\[\]*?]'){throw 'Use an exact task name from Task Scheduler Library.'}
    if($record.Url){
        $uri=$null
        if(-not[uri]::TryCreate($record.Url,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -notin @('http','https') -or $uri.UserInfo -or $uri.Query -or $uri.Fragment){throw 'Use an HTTP/HTTPS URL without credentials, query parameters or a fragment.'}
    }
    [pscustomobject]$record
}
function Test-SameSiteHost {
    param($Left,$Right)
    foreach($field in @('Executable','ConfigPath','SiteName','Path','Port','TaskName')){if([string]$Left.$field -ine [string]$Right.$field){return $false}}
    return $true
}
function Assert-SiteHostRetargetable {
    param($Previous)
    try{$oldProcesses=@(Get-SiteProcesses $Previous)}catch{
        if(-not $Previous.TaskName -or -not $_.Exception.Data.Contains('S2H.ProcessVisibility')){throw}
        $oldTask=Get-SiteTask $Previous
        if([string]$oldTask.State -in @('Running','Queued')){throw 'Stop the existing site task before changing its hosting details.'}
        if((Get-SiteWebStatus $Previous.Url) -like 'HTTP *'){throw 'The old endpoint still responds. Inspect it before changing hosting details.'}
        $oldProcesses=@()
    }
    if($oldProcesses.Count){throw 'Stop the existing site before changing its hosting details. Display name and URL can be edited while it runs.'}
    if($Previous.TaskName -and [string](Get-SiteTask $Previous).State -in @('Running','Queued')){throw 'Stop the existing task before changing its hosting details.'}
}
function Assert-SiteRegistration {
    param($Site,[object[]]$Catalog,$Previous=$null)
    $configured=[bool]($Site.ConfigPath -or $Site.Path)
    if(-not $configured){if($Site.CanControl -or $Site.SiteName -or $Site.Executable -or $Site.Port -or $Site.TaskName){throw 'Supply hosting details or keep this an observation-only placeholder.'};return}
    $null=Assert-LocalSitePath $Site.Executable 'IIS Express executable'
    $approved=@('C:\Program Files (x86)\IIS Express\iisexpress.exe','C:\Program Files\IIS Express\iisexpress.exe')
    if($Site.Executable -notin $approved -or -not(Test-Path -LiteralPath $Site.Executable -PathType Leaf)){throw 'Select the installed x86 or x64 IIS Express executable.'}
    if($Site.ConfigPath){
        $null=Assert-LocalSitePath $Site.ConfigPath 'configuration file'
        if(-not $Site.SiteName -or $Site.Path -or $Site.Port){throw 'Configuration mode needs a site name and no folder/port override.'}
        $config=Get-SiteConfiguration $Site
        if(-not(Test-Path -LiteralPath $config.Root -PathType Container)){throw 'The configured site folder is missing.'}
    }else{
        $null=Assert-LocalSitePath $Site.Path 'site folder'
        $port=0
        if(-not[int]::TryParse($Site.Port,[ref]$port) -or $port -lt 1 -or $port -gt 65535 -or -not(Test-Path -LiteralPath $Site.Path -PathType Container)){throw 'A folder host needs an existing folder and valid port.'}
        if($Site.CanControl -or $Site.SiteName -or $Site.TaskName){throw 'Folder/port registrations are observation-only. Use Create new for a dedicated managed configuration.'}
    }
    foreach($other in $Catalog){
        if($other.Id -eq $Site.Id){continue}
        if($Site.ConfigPath -and $other.ConfigPath -and (Test-SitePathEqual $other.ConfigPath $Site.ConfigPath) -and $other.SiteName -ieq $Site.SiteName){throw 'This configuration and site are already registered.'}
        if($Site.Path -and $other.Path -and (Test-SitePathEqual $other.Path $Site.Path) -and [string]$other.Port -eq [string]$Site.Port){throw 'This folder and port are already registered.'}
        if($Site.TaskName -and $other.TaskName -ieq $Site.TaskName){throw 'This scheduled task is already registered.'}
    }
    # Renaming or changing the browser URL is safe while running; retargeting an active/unverified host is not.
    if($null -ne $Previous -and -not(Test-SameSiteHost $Previous $Site) -and ($Previous.ConfigPath -or $Previous.Path)){
        Assert-SiteHostRetargetable $Previous
    }
    if($Site.CanControl){
        if($Site.Executable -ine $approved[0] -and ($null -eq $Previous -or -not $Previous.CanControl -or -not(Test-SameSiteHost $Previous $Site))){throw 'New managed sites use x86 IIS Express. x64 entries can be observed.'}
        $verifiedTask=Get-SiteTask $Site
        try{$processes=@(Get-SiteProcesses $Site)}catch{if($verifiedTask -and $_.Exception.Data.Contains('S2H.ProcessVisibility')){$processes=@()}else{throw}}
        if($processes.Count -gt 1){throw 'Multiple matching hosts prevent enabling controls.'}
        foreach($process in $processes){Assert-SiteOwner $process}
        if($null -eq $Previous -or -not $Previous.CanControl -or -not(Test-SameSiteHost $Previous $Site)){
            # A /config host can share one process with other sites via /siteid or implicit selection. Do not grant control over it.
            $all=@(Get-CimInstance Win32_Process -Filter "Name = 'iisexpress.exe'")
            foreach($process in $all){if((Test-SitePathEqual $process.ExecutablePath $Site.Executable) -and (Test-SitePathEqual (Get-SiteArgument $process.CommandLine 'config') $Site.ConfigPath) -and -not(Test-SiteProcess $Site $process)){throw 'This configuration is used by another host selection. Use a dedicated configuration before enabling controls.'}}
        }
    }
}
function New-SiteHostConfiguration {
    param($Site,[string]$Root,[object[]]$Catalog)
    $folder=Assert-LocalSitePath $Site.Path 'project folder'
    if(-not(Test-Path -LiteralPath $folder -PathType Container)){throw 'The project folder does not exist on the target computer.'}
    $port=0
    if(-not[int]::TryParse($Site.Port,[ref]$port) -or $port -lt 1024 -or $port -gt 65535){throw 'Choose a localhost HTTP port between 1024 and 65535.'}
    if(@([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()|Where-Object Port -eq $port).Count){throw 'That port is already in use. Choose another port.'}
    foreach($other in $Catalog){
        if([string]$other.Port -eq [string]$port){throw 'That port is already registered.'}
        if($other.Url){$uri=[uri]$other.Url;if($uri.Port -eq $port){throw 'That port is already registered.'}}
        if($other.ConfigPath){
            # Read only binding summaries, never application connection strings.
            try{$binding=(Get-SiteConfiguration $other).Bindings}catch{$binding=''}
            if($binding -match (':'+$port+':')){throw 'That port is reserved in an existing configuration.'}
        }
    }
    $Site.Executable='C:\Program Files (x86)\IIS Express\iisexpress.exe'
    $template=Join-Path (Split-Path -Parent $Site.Executable) 'AppServer\applicationhost.config'
    $settings=New-Object Xml.XmlReaderSettings;$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
    $reader=[Xml.XmlReader]::Create($template,$settings)
    try{$xml=New-Object Xml.XmlDocument;$xml.XmlResolver=$null;$xml.Load($reader)}finally{$reader.Dispose()}
    $sites=$xml.SelectSingleNode('/configuration/system.applicationHost/sites')
    if($null -eq $sites -or $null -eq $xml.SelectSingleNode('/configuration/system.applicationHost/applicationPools/add[@name="Clr4IntegratedAppPool"]')){throw 'The installed IIS Express template is unsupported.'}
    foreach($node in @($sites.SelectNodes('site'))){[void]$sites.RemoveChild($node)}
    foreach($node in @($xml.SelectNodes('/configuration/location[@path!=""]'))){if($node.GetAttribute('path') -ne '.') {[void]$node.ParentNode.RemoveChild($node)}}
    $Site.SiteName=$Site.Id
    $siteNode=$xml.CreateElement('site');$siteNode.SetAttribute('name',$Site.SiteName);$siteNode.SetAttribute('id','1');$siteNode.SetAttribute('serverAutoStart','true')
    $app=$xml.CreateElement('application');$app.SetAttribute('path','/');$app.SetAttribute('applicationPool','Clr4IntegratedAppPool')
    $vdir=$xml.CreateElement('virtualDirectory');$vdir.SetAttribute('path','/');$vdir.SetAttribute('physicalPath',$folder);[void]$app.AppendChild($vdir);[void]$siteNode.AppendChild($app)
    $bindings=$xml.CreateElement('bindings');$binding=$xml.CreateElement('binding');$binding.SetAttribute('protocol','http');$binding.SetAttribute('bindingInformation',('*:'+$port+':localhost'));[void]$bindings.AppendChild($binding);[void]$siteNode.AppendChild($bindings);[void]$sites.AppendChild($siteNode)
    $hostRoot=Join-Path $Root ('Hosts\'+$Site.Id+'-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($hostRoot)
    $Site.ConfigPath=Join-Path $hostRoot 'applicationhost.config';$Site.Path='';$Site.Port='';$Site.TaskName='';$Site.Url='http://localhost:'+$port+'/'
    $writerSettings=New-Object Xml.XmlWriterSettings;$writerSettings.Indent=$true;$writerSettings.NewLineChars="`r`n";$writerSettings.NewLineHandling=[Xml.NewLineHandling]::Replace;$writerSettings.Encoding=New-Object Text.UTF8Encoding($false)
    try{
        $writer=[Xml.XmlWriter]::Create($Site.ConfigPath,$writerSettings)
        try{$xml.Save($writer)}finally{$writer.Dispose()}
        [IO.File]::AppendAllText($Site.ConfigPath,"`r`n",(New-Object Text.UTF8Encoding($false)))
        if($Site.CanControl){
            # A dedicated, on-demand task gives normal desktop sessions an exact lifecycle target. No boot/login trigger or stored password.
            $Site.TaskName='S2HIisExpressManager-'+$Site.Id+'-'+[guid]::NewGuid().ToString('N')
            $action=New-ScheduledTaskAction -Execute $Site.Executable -Argument ('/config:"'+$Site.ConfigPath+'" /site:"'+$Site.SiteName+'" /systray:false') -WorkingDirectory $hostRoot
            $principal=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
            $taskSettings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([timespan]::Zero) -MultipleInstances IgnoreNew
            Register-ScheduledTask -TaskName $Site.TaskName -TaskPath '\' -Action $action -Principal $principal -Settings $taskSettings -Description 'On-demand IIS Express host created by the site manager; requires the owning user to be signed in.'|Out-Null
        }
    }catch{
        if($Site.TaskName -like ('S2HIisExpressManager-'+$Site.Id+'-*')){
            $createdTask=Get-ScheduledTask -TaskName $Site.TaskName -TaskPath '\' -ErrorAction SilentlyContinue
            if($createdTask -and (Test-SitePathEqual $createdTask.Actions[0].Execute $Site.Executable) -and [string]$createdTask.State -notin @('Running','Queued')){Unregister-ScheduledTask -InputObject $createdTask -Confirm:$false}
        }
        # This directory was just created by this call, directly under this installation's Hosts folder.
        $resolved=[IO.Path]::GetFullPath($hostRoot)
        if([IO.Path]::GetDirectoryName($resolved) -eq [IO.Path]::GetFullPath((Join-Path $Root 'Hosts'))){Remove-Item -LiteralPath $resolved -Recurse -Force}
        throw
    }
    return $hostRoot
}
function Invoke-SiteCatalogChange {
    param([string]$Action,$Payload,[string]$Root)
    $catalogPath=Join-Path $Root 'sites.json'
    $revision=Get-SiteCatalogRevision $catalogPath
    if($null -eq $Payload -or $Payload.ExpectedRevision -cne $revision){throw 'The site list changed since this editor opened. Refresh and reopen the editor; no changes were saved.'}
    $catalog=@(Read-SiteCatalog $catalogPath);$generated=$null;$committed=$false;$temp=$catalogPath+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        $site=ConvertTo-SiteDefinition $Payload.Site
        $found=@($catalog|Where-Object Id -eq $site.Id)
        if($Action -in @('AddSite','CreateSite')){
            if($found.Count){throw 'That site ID is already registered.'}
            if($Action -eq 'CreateSite'){$generated=New-SiteHostConfiguration $site $Root $catalog}
            Assert-SiteRegistration $site $catalog
            $next=@($catalog)+@($site)
        }elseif($Action -eq 'EditSite'){
            if($found.Count -ne 1){throw 'The selected site no longer exists.'}
            # Keep unknown future fields on edited entries as well as untouched entries.
            $previous=$found[0];$merged=$previous.PSObject.Copy()
            foreach($property in $site.PSObject.Properties){$merged.$($property.Name)=$property.Value}
            if(Test-SameSiteHost $previous $site){
                # Metadata-only edits must still work for observation-only configs that this token cannot read.
                if($site.CanControl -and -not $previous.CanControl){Assert-SiteRegistration $site $catalog $previous}
            }else{Assert-SiteRegistration $site $catalog $previous}
            $next=@($catalog|ForEach-Object {if($_.Id -eq $site.Id){$merged}else{$_}})
        }elseif($Action -eq 'RemoveSite'){
            if($found.Count -ne 1){throw 'The selected site no longer exists.'}
            $next=@($catalog|Where-Object Id -ne $site.Id)
        }else{throw 'Unsupported catalog operation.'}
        $json=ConvertTo-Json -InputObject @($next) -Depth 12
        [IO.File]::WriteAllText($temp,($json -replace '\r?\n',"`r`n")+"`r`n",(New-Object Text.UTF8Encoding($false)))
        $null=@(Read-SiteCatalog $temp)
        # Detect edits by external tools before the atomic replace, in addition to the worker mutex.
        if((Get-SiteCatalogRevision $catalogPath) -cne $revision){throw 'The site list changed while saving. Refresh before trying again.'}
        $history=Join-Path $Root 'CatalogHistory';[void][IO.Directory]::CreateDirectory($history)
        $backup=Join-Path $history ([datetime]::UtcNow.ToString('yyyyMMddTHHmmssfff')+'-'+[guid]::NewGuid().ToString('N')+'.json')
        [IO.File]::Replace($temp,$catalogPath,$backup)
        $committed=$true
        return ('Site '+$site.Name+$(if($Action -eq 'RemoveSite'){' removed from the manager. Its files and running host were left unchanged.'}elseif($Action -eq 'CreateSite'){' created and registered. Use Start when ready; no host was started.'}else{' saved. No host was restarted.'}))
    }finally{
        if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp}
        if($generated -and -not $committed){
            if($site.TaskName){$createdTask=Get-SiteTask $site;if([string]$createdTask.State -in @('Running','Queued')){throw 'The new site task started concurrently. Its task and configuration were preserved for inspection.'};Unregister-ScheduledTask -InputObject $createdTask -Confirm:$false}
            $resolved=[IO.Path]::GetFullPath($generated);$expected=[IO.Path]::GetFullPath((Join-Path $Root 'Hosts'))
            if([IO.Path]::GetDirectoryName($resolved) -eq $expected -and [IO.Path]::GetFileName($resolved) -match '^[a-z0-9-]+-[a-f0-9]{32}$'){Remove-Item -LiteralPath $resolved -Recurse -Force}
        }
    }
}
