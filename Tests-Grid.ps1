[CmdletBinding()]
param([string]$AssemblyPath='')
$ErrorActionPreference='Stop'
if(-not $AssemblyPath){$AssemblyPath=Join-Path $PSScriptRoot 'bin\S2HIisExpressManager.exe'}
Add-Type -AssemblyName System.Windows.Forms
$assembly=[Reflection.Assembly]::LoadFrom($AssemblyPath)
$brand=$assembly.GetType('S2HIisExpressManager.Branding')
[string]$assemblyDirectory=Split-Path -Parent $AssemblyPath
$brand.GetMethod('Initialize').Invoke($null,@($assemblyDirectory))|Out-Null
$form=[Activator]::CreateInstance($assembly.GetType('S2HIisExpressManager.ManagerForm'),@($true,$null))
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$grid=$form.GetType().GetField('grid',$flags).GetValue($form)
$grid.BindingContext=New-Object Windows.Forms.BindingContext
$apply=$form.GetType().GetMethod('ApplyReply',$flags)
$script:gridErrors=0
$grid.add_DataError({param($sender,$eventArgs) $script:gridErrors++;$eventArgs.ThrowException=$true})
function New-GridReply([int]$Count){
    $reply=[Activator]::CreateInstance($assembly.GetType('S2HIisExpressManager.Reply'))
    $reply.Sites=[Activator]::CreateInstance([Collections.Generic.List`1].MakeGenericType($assembly.GetType('S2HIisExpressManager.Site')))
    for($index=0;$index -lt $Count;$index++){
        $row=[Activator]::CreateInstance($assembly.GetType('S2HIisExpressManager.Site'))
        $row.Id='test-'+$index;$row.Name='Test '+$index;$row.Process='Stopped'
        $reply.Sites.Add($row)
    }
    $reply.Ok=$true;$reply.CheckedUtc=[DateTime]::UtcNow.ToString('o');$reply.Message='Grid regression fixture';$reply
}
try {
    $apply.Invoke($form,@((New-GridReply 7),$null))|Out-Null
    if($grid.Rows.Count -ne 7){throw 'Initial binding did not populate seven rows.'}
    $grid.CurrentCell=$grid.Rows[6].Cells[0]
    $apply.Invoke($form,@((New-GridReply 6),'test-6'))|Out-Null
    if($grid.Rows.Count -ne 6 -or $grid.CurrentRow.DataBoundItem.Id -eq 'test-6'){throw 'Deleted last row is still selected.'}
    $grid.CurrentCell=$grid.Rows[5].Cells[0]
    $apply.Invoke($form,@((New-GridReply 1),'test-5'))|Out-Null
    if($grid.Rows.Count -ne 1){throw 'Shortened binding retained stale rows.'}
    $apply.Invoke($form,@((New-GridReply 0),'test-0'))|Out-Null
    if($grid.Rows.Count -ne 0 -or $null -ne $grid.CurrentRow -or $script:gridErrors){throw 'Empty binding retained a selection or produced a data error.'}
    'PASS: selected last row removal, shortened list, and empty list; zero DataGridView errors.'
} finally {$form.Dispose()}
