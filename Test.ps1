# SE 12-08-26 - Build once, then run isolated regression suites under the app's x86 .NET Framework environment.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
& (Join-Path $PSScriptRoot 'Build.ps1')|Out-Null
$windowsPowerShell=Join-Path $env:WINDIR 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
if(-not(Test-Path -LiteralPath $windowsPowerShell)){$windowsPowerShell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'}
foreach($name in @('Tests.ps1','Tests-Catalog.ps1','Tests-BrandProfiles.ps1','Tests-Grid.ps1','Tests-Settings.ps1')){
    & $windowsPowerShell -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -STA -File (Join-Path $PSScriptRoot $name)
    if($LASTEXITCODE -ne 0){throw ($name+' failed.')}
}
& (Join-Path $PSScriptRoot 'Tests-Transport.ps1')
'All suites passed.'
