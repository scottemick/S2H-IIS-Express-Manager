# SE 12-08-26 - Check portable defaults and remote path validation in disposable profiles.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ManagerSettings.ps1')
$fixture=Join-Path $PSScriptRoot ('SettingsTest-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    $defaults=Get-ManagerSettings $fixture
    if(-not $defaults.IsLocal -or $defaults.TargetHost -ine $env:COMPUTERNAME -or $defaults.ServerDirectory -ine $fixture -or $defaults.InstanceKey.Length -ne 24){throw 'Portable local defaults are incorrect.'}
    $path=Join-Path $fixture 'manager.json'
    @{TargetHost='EXAMPLE-DEV';ServerDirectory='D:\Tools\SiteManager';AccessDirectory=''}|ConvertTo-Json|Set-Content -LiteralPath $path -Encoding UTF8
    $remote=Get-ManagerSettings $fixture
    if($remote.IsLocal -or $remote.AccessDirectory -cne '\\EXAMPLE-DEV\D$\Tools\SiteManager' -or $remote.InstanceKey -ceq $defaults.InstanceKey){throw 'Remote administrative-share mapping or target-state isolation is incorrect.'}
    @{TargetHost='EXAMPLE-DEV';ServerDirectory='D:\Tools\SiteManager';AccessDirectory='\\EXAMPLE-DEV\Tools\SiteManager'}|ConvertTo-Json|Set-Content -LiteralPath $path -Encoding UTF8
    if((Get-ManagerSettings $fixture).AccessDirectory -cne '\\EXAMPLE-DEV\Tools\SiteManager'){throw 'Custom remote share was ignored.'}
    foreach($profile in @(@{TargetHost='https://example.com'},@{ServerDirectory='relative\path'},@{ServerDirectory='C:\Tools:stream'},@{TargetHost='EXAMPLE-DEV';AccessDirectory='C:\Local'})){
        $profile|ConvertTo-Json|Set-Content -LiteralPath $path -Encoding UTF8
        $rejected=$false;try{Get-ManagerSettings $fixture|Out-Null}catch{$rejected=$true}
        if(-not $rejected){throw 'Invalid manager settings were accepted.'}
    }
    'PASS portable defaults, remote/custom shares, isolated target state and invalid-setting rejection.'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($PSScriptRoot) -or [IO.Path]::GetFileName($resolved) -notmatch '^SettingsTest-[a-f0-9]{32}$'){throw 'Unexpected cleanup path.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
