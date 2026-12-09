# SE 12-08-26 - Package the approved transparent PNG as a multi-size Windows ICO without changing the artwork.
[CmdletBinding()]
param(
    [string]$SourcePath=(Join-Path $PSScriptRoot 'Assets\Foldspace-icon.png'),
    [string]$OutputPath=(Join-Path $PSScriptRoot 'Assets\Foldspace.ico')
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$source=$SourcePath
$output=$OutputPath
$image=[Drawing.Bitmap]::new($source)
$frames=[Collections.Generic.List[byte[]]]::new()
$sizes=@(16,24,32,48,64,128,256)
try {
    if($image.GetPixel(0,0).A -ne 0){throw 'The approved icon must retain a transparent outer background.'}
    foreach($size in $sizes){
        $bitmap=[Drawing.Bitmap]::new($size,$size,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $graphics=[Drawing.Graphics]::FromImage($bitmap)
            try {$graphics.CompositingMode=[Drawing.Drawing2D.CompositingMode]::SourceCopy;$graphics.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic;$graphics.PixelOffsetMode=[Drawing.Drawing2D.PixelOffsetMode]::HighQuality;$graphics.DrawImage($image,[Drawing.Rectangle]::new(0,0,$size,$size))}finally{$graphics.Dispose()}
            $stream=[IO.MemoryStream]::new()
            try {$bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png);$frames.Add($stream.ToArray())}finally{$stream.Dispose()}
        }finally{$bitmap.Dispose()}
    }
    $stream=[IO.File]::Create($output)
    $writer=[IO.BinaryWriter]::new($stream)
    try {
        $writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]$sizes.Count)
        $offset=6+16*$sizes.Count
        for($index=0;$index -lt $sizes.Count;$index++){
            $dimension=if($sizes[$index] -eq 256){0}else{$sizes[$index]}
            $writer.Write([byte]$dimension);$writer.Write([byte]$dimension);$writer.Write([byte]0);$writer.Write([byte]0)
            $writer.Write([uint16]1);$writer.Write([uint16]32);$writer.Write([uint32]$frames[$index].Length);$writer.Write([uint32]$offset)
            $offset+=$frames[$index].Length
        }
        foreach($frame in $frames){$writer.Write([byte[]]$frame)}
    }finally{$writer.Dispose()}
}finally{$image.Dispose()}
Get-Item -LiteralPath $output|Select-Object FullName,Length
