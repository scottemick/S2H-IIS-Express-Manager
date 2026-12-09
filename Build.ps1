# SE 12-08-26 - Compile against Windows' existing .NET Framework 4.8. No NuGet packages or server runtime install.
[CmdletBinding()]
param([string]$OutputDirectory='')
$ErrorActionPreference='Stop'
if(-not $OutputDirectory){$OutputDirectory=Join-Path $PSScriptRoot 'bin'}
$ref='C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8'
$sdk=(& dotnet --list-sdks | Select-Object -Last 1) -replace '^([^ ]+) \[(.*)\]$','$2\$1'
$compiler=Join-Path $sdk 'Roslyn\bincore\csc.dll'
if (-not (Test-Path -LiteralPath $compiler)) { throw 'A .NET SDK with the C# compiler is required to build.' }
$output=[IO.Path]::GetFullPath($OutputDirectory)
[void][IO.Directory]::CreateDirectory($output)
$references=@('mscorlib','System','System.Core','System.Drawing','System.Windows.Forms','System.Web.Extensions','WindowsBase','PresentationCore','PresentationFramework','System.Xaml','WindowsFormsIntegration') | ForEach-Object { '/reference:' + (Join-Path $ref ($_ + '.dll')) }
& (Join-Path $PSScriptRoot 'Build-Icon.ps1') | Out-Null
$branding=@(('/win32icon:'+(Join-Path $PSScriptRoot 'Assets\Foldspace.ico')),('/resource:'+(Join-Path $PSScriptRoot 'Assets\Foldspace.ico')+',S2H.Icon'),('/resource:'+(Join-Path $PSScriptRoot 'Assets\Foldspace-splash.png')+',S2H.Splash'))
& dotnet $compiler /nologo /noconfig /nostdlib /target:winexe /platform:x86 /langversion:7.3 /optimize+ $branding ('/resource:' + (Join-Path $PSScriptRoot 'LICENSE') + ',S2H.LICENSE') ('/win32manifest:' + (Join-Path $PSScriptRoot 'app.manifest')) ('/out:' + (Join-Path $output 'S2HIisExpressManager.exe')) $references (Join-Path $PSScriptRoot 'S2HIisExpressManager.cs') (Join-Path $PSScriptRoot 'ManagerSettings.cs') (Join-Path $PSScriptRoot 'Branding.cs') (Join-Path $PSScriptRoot 'SplashVideo.cs') (Join-Path $PSScriptRoot 'SiteEditor.cs')
if ($LASTEXITCODE -ne 0) { throw "Compiler failed: $LASTEXITCODE" }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'S2HIisExpressManager.exe.config') -Destination $output
foreach ($name in @('Client.ps1','Worker.ps1','ManagerSettings.ps1','SiteFunctions.ps1','CatalogFunctions.ps1','manager.example.json','branding.example.json','sites.example.json','LICENSE')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $output }
if (-not (Test-Path -LiteralPath (Join-Path $output 'sites.json'))) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'sites.example.json') -Destination (Join-Path $output 'sites.json') }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Assets\Foldspace.ico') -Destination (Join-Path $output 'Foldspace.ico')
if (-not (Test-Path -LiteralPath (Join-Path $output 'branding.json'))) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'branding.example.json') -Destination (Join-Path $output 'branding.json') }
[void][IO.Directory]::CreateDirectory((Join-Path $output 'Branding'))
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Branding-README.txt') -Destination (Join-Path $output 'Branding\README.txt')
Get-Item -LiteralPath (Join-Path $output 'S2HIisExpressManager.exe') | Select-Object FullName,Length
