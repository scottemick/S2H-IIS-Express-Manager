# SE 12-08-26 - Verify independent install branding, file selection, invalid-input fallbacks and preserved MIT attribution.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
if([IntPtr]::Size -ne 4){throw 'Run in x86 Windows PowerShell to match the application.'}
Add-Type -AssemblyName System.Drawing
$assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'bin\S2HIisExpressManager.exe')))
$brand=$assembly.GetType('S2HIisExpressManager.Branding');$checks=0
function Assert-Brand {param([bool]$Condition,[string]$Name);if(-not $Condition){throw ('FAILED: '+$Name)};$script:checks++;'PASS '+$Name}
function Read-Brand {param([string]$Root);$brand.GetMethod('Initialize').Invoke($null,@($Root));$brand.GetProperty('Current').GetValue($null,$null)}
$fixture=Join-Path $PSScriptRoot ('BrandProfileTest-'+[guid]::NewGuid().ToString('N'))
$media=Join-Path $fixture 'Branding';[void][IO.Directory]::CreateDirectory($media)
try{
    $profile=Read-Brand $fixture
    Assert-Brand ($profile.DisplayName -eq 'S2H IIS Express Manager' -and $profile.UseBuiltInArtwork) 'Missing profile retains the S2H Foldspace defaults'
    $company=@{DisplayName='Example IIS Express Manager';BrandName='Example';AuthorLine='';AccentColor='#0069A5';UseBuiltInArtwork=$false;UseBuiltInIcon=$false;SplashFile='';IconFile='';FallbackImage=''}
    $company|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $fixture 'branding.json') -Encoding UTF8
    $profile=Read-Brand $fixture
    Assert-Brand ($profile.DisplayName -eq 'Example IIS Express Manager' -and -not $profile.UseBuiltInArtwork) 'Company profile changes only its own installation'
    $background=$brand.GetMethod('LoadSplash').Invoke($null,@())
    try{Assert-Brand ($background.Width -eq 960 -and $background.Height -eq 540) 'Unbranded company media falls back to a neutral background'}finally{$background.Dispose()}
    $picture=New-Object Drawing.Bitmap(160,90)
    try{$g=[Drawing.Graphics]::FromImage($picture);try{$g.Clear([Drawing.Color]::CornflowerBlue)}finally{$g.Dispose()};$picture.Save((Join-Path $media 'company.png'),[Drawing.Imaging.ImageFormat]::Png)}finally{$picture.Dispose()}
    $company.SplashFile='company.png';$company|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $fixture 'branding.json') -Encoding UTF8
    $null=Read-Brand $fixture;$background=$brand.GetMethod('LoadSplash').Invoke($null,@())
    try{Assert-Brand ($background.Width -eq 160 -and $background.GetPixel(0,0).ToArgb() -eq [Drawing.Color]::CornflowerBlue.ToArgb()) 'Custom company image is loaded without rebuilding'}finally{$background.Dispose()}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Assets\Foldspace.ico') -Destination (Join-Path $media 'app.ico')
    $null=Read-Brand $fixture
    Assert-Brand ($brand.GetProperty('IconPath').GetValue($null,$null) -eq (Join-Path $media 'app.ico')) 'Drop-in app.ico overrides the built-in icon'
    Copy-Item -LiteralPath (Join-Path $media 'company.png') -Destination (Join-Path $media 'splash.png')
    $company.SplashFile='';$company|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $fixture 'branding.json') -Encoding UTF8
    $null=Read-Brand $fixture
    Assert-Brand ($brand.GetProperty('MediaPath').GetValue($null,$null) -eq (Join-Path $media 'splash.png')) 'Conventional splash filename wins automatic image selection'
    [IO.File]::WriteAllText((Join-Path $media 'splash.mp4'),'Invalid video used only to test selection and image fallback.')
    $null=Read-Brand $fixture
    Assert-Brand ([bool]$brand.GetProperty('HasVideo').GetValue($null,$null)) 'A drop-in video is detected before the fallback image'
    $background=$brand.GetMethod('LoadSplash').Invoke($null,@())
    try{Assert-Brand ($background.Width -eq 160) 'Video profiles retain an image fallback'}finally{$background.Dispose()}
    foreach($bad in @('..\outside.png','https://example.com/logo.png','\\server\share\image.png','C:\private.png','payload.ps1','splash.png:alternate')){
        $resolved=$brand.GetMethod('Resolve').Invoke($null,@($bad,[string[]]@('.png'),[long]20971520))
        Assert-Brand ($null -eq $resolved) ('External or unsupported media path is rejected: '+$bad)
    }
    $oversize=[IO.File]::Create((Join-Path $media 'oversize.png'));try{$oversize.SetLength(20971521)}finally{$oversize.Dispose()}
    $resolved=$brand.GetMethod('Resolve').Invoke($null,@('oversize.png',[string[]]@('.png'),[long]134217728))
    Assert-Brand ($null -eq $resolved) 'Image size limit applies to automatic and explicit selection'
    $company.AccentColor='bad-color';$company.DisplayName=('X'*100)+"`r`n";$company|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $fixture 'branding.json') -Encoding UTF8
    $profile=Read-Brand $fixture
    Assert-Brand ($profile.DisplayName.Length -eq 80 -and $profile.DisplayName -notmatch '[\r\n]') 'Brand names are bounded and cannot add control characters'
    $color=$brand.GetProperty('Accent').GetValue($null,$null)
    Assert-Brand ($color.A -eq 255) 'Invalid accent colors fall back to a visible default'
    [IO.File]::WriteAllText((Join-Path $fixture 'branding.json'),'{broken')
    $profile=Read-Brand $fixture
    Assert-Brand ($profile.DisplayName -eq 'S2H IIS Express Manager' -and $brand.GetProperty('Warning').GetValue($null,$null)) 'Malformed branding settings cannot prevent app startup'
    $stream=$assembly.GetManifestResourceStream('S2H.LICENSE');$reader=New-Object IO.StreamReader($stream)
    try{Assert-Brand ($reader.ReadToEnd() -match 'Scott Emick \(S2H\)') 'Company branding preserves the embedded MIT attribution'}finally{$reader.Dispose()}
    "All $script:checks branding checks passed."
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if([IO.Path]::GetDirectoryName($resolved) -ne [IO.Path]::GetFullPath($PSScriptRoot) -or [IO.Path]::GetFileName($resolved) -notmatch '^BrandProfileTest-[a-f0-9]{32}$'){throw 'Branding fixture cleanup path is invalid.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
