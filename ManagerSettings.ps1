# SE 12-08-26 - An installation works locally by default. Optional remote settings contain paths, never credentials.
function Get-ManagerSettings {
    param([string]$Directory=$PSScriptRoot)
    $directoryPath=[IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $values=@{TargetHost='';ServerDirectory='';AccessDirectory=''}
    $path=Join-Path $directoryPath 'manager.json'
    if(Test-Path -LiteralPath $path){
        if((Get-Item -LiteralPath $path).Length -gt 65536){throw 'Manager settings are too large.'}
        $profile=Get-Content -LiteralPath $path -Raw -Encoding UTF8|ConvertFrom-Json
        foreach($key in @($values.Keys)){
            if($null -ne $profile.PSObject.Properties[$key]){$values[$key]=([string]$profile.$key).Trim()}
            if($values[$key] -match '[\x00-\x1f\x7f"`]'){throw 'Manager settings contain an invalid character.'}
        }
    }
    $target=if($values.TargetHost){$values.TargetHost}else{$env:COMPUTERNAME}
    if($target -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{0,252}$'){throw 'TargetHost must be a Windows computer name or DNS hostname.'}
    $localNames=@($env:COMPUTERNAME,'localhost')
    if($env:USERDNSDOMAIN){$localNames+=($env:COMPUTERNAME+'.'+$env:USERDNSDOMAIN)}
    $isLocal=$target -in $localNames
    $serverRoot=if($values.ServerDirectory){$values.ServerDirectory}else{$directoryPath}
    if($serverRoot -notmatch '^[a-zA-Z]:\\' -or $serverRoot.Substring(2).Contains(':') -or $serverRoot -match '[%*?]'){throw 'ServerDirectory must be an absolute local drive path on the target computer.'}
    $serverRoot=[IO.Path]::GetFullPath($serverRoot).TrimEnd('\')
    if($isLocal){$accessRoot=$serverRoot}
    elseif($values.AccessDirectory){$accessRoot=$values.AccessDirectory}
    else{$accessRoot='\\'+$target+'\'+$serverRoot[0]+'$'+$serverRoot.Substring(2)}
    if(-not $isLocal -and ($accessRoot -notmatch '^\\\\[^\\]+\\[^\\]+' -or $accessRoot -match '[%*?]')){throw 'AccessDirectory must be a UNC folder for the remote installation.'}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$key=([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(($target+'|'+$serverRoot).ToLowerInvariant())))).Replace('-','').Substring(0,24)}finally{$hash.Dispose()}
    [pscustomobject]@{TargetHost=$target;ServerDirectory=$serverRoot;AccessDirectory=$accessRoot;IsLocal=$isLocal;InstanceKey=$key}
}
