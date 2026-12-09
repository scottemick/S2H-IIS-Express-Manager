# SE 12-08-26 - Copy a built portable installation while preserving its catalog and company branding.
[CmdletBinding()]
param([string]$Destination='',[switch]$CreateShortcuts)
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'bin'
if(-not(Test-Path -LiteralPath (Join-Path $source 'S2HIisExpressManager.exe'))){throw 'Run Build.ps1 before installing.'}
if(-not $Destination){$Destination=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'S2H\IisExpressManager'}
$destinationRoot=[IO.Path]::GetFullPath($Destination).TrimEnd('\')
if($destinationRoot -eq [IO.Path]::GetPathRoot($destinationRoot).TrimEnd('\') -or $destinationRoot -ieq [IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')){throw 'Choose a dedicated installation folder.'}
if($destinationRoot -ieq [IO.Path]::GetFullPath($source).TrimEnd('\')){throw 'The build folder is already a portable installation.'}
if(Test-Path -LiteralPath $destinationRoot){
    if(@(Get-ChildItem -LiteralPath $destinationRoot -Force).Count -and -not(Test-Path -LiteralPath (Join-Path $destinationRoot 'S2HIisExpressManager.exe'))){throw 'The destination is not an existing manager installation or an empty folder.'}
}
[void][IO.Directory]::CreateDirectory($destinationRoot)
$files=@('S2HIisExpressManager.exe','S2HIisExpressManager.exe.config','Client.ps1','Worker.ps1','ManagerSettings.ps1','SiteFunctions.ps1','CatalogFunctions.ps1','LICENSE','Foldspace.ico','manager.example.json','branding.example.json','sites.example.json')
foreach($file in $files){Copy-Item -LiteralPath (Join-Path $source $file) -Destination (Join-Path $destinationRoot $file)}
foreach($name in @('sites','branding')){if(-not(Test-Path -LiteralPath (Join-Path $destinationRoot ($name+'.json')))){Copy-Item -LiteralPath (Join-Path $source ($name+'.example.json')) -Destination (Join-Path $destinationRoot ($name+'.json'))}}
$media=Join-Path $destinationRoot 'Branding';[void][IO.Directory]::CreateDirectory($media)
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Branding-README.txt') -Destination (Join-Path $media 'README.txt')
if($CreateShortcuts){
    $shell=New-Object -ComObject WScript.Shell
    foreach($folder in @([Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('Programs'))){
        $path=Join-Path $folder 'S2H IIS Express Manager.lnk';$link=$shell.CreateShortcut($path)
        if((Test-Path -LiteralPath $path) -and $link.TargetPath -ine (Join-Path $destinationRoot 'S2HIisExpressManager.exe')){throw 'A different installation owns the shortcut. Rename it before creating this shortcut.'}
        $link.TargetPath=Join-Path $destinationRoot 'S2HIisExpressManager.exe';$link.WorkingDirectory=$destinationRoot
        $link.IconLocation=(Join-Path $destinationRoot 'Foldspace.ico')+',0';$link.Description='Manage IIS Express sites';$link.Save()
    }
}
Get-Item -LiteralPath (Join-Path $destinationRoot 'S2HIisExpressManager.exe')|Select-Object FullName,Length
