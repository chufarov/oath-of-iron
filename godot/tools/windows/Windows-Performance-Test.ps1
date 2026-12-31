param(
  [ValidateRange(0,3)][int]$Quality=1,
  [ValidateSet('economy','normal')][string]$MemoryPolicy='economy',
  [ValidateSet('gl_compatibility','forward_plus')][string]$Renderer='gl_compatibility',
  [ValidateRange(100,4000)][int]$Samples=120,
  [ValidateRange(1,5)][int]$Runs=3,
  [ValidatePattern('^[a-z0-9,-]*$')][string]$Scenes='',
  [switch]$HeadlessDiagnostic,
  [string]$SnapshotBase64='',
  [string]$RunIdPrefix='windows',
  [string]$OutputRoot=(Join-Path $PSScriptRoot 'Benchmarks')
)
$ErrorActionPreference='Stop'
$snapshot=$null
if($SnapshotBase64){
  $snapshot=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($SnapshotBase64)) | ConvertFrom-Json
  if($snapshot.version -ne 1 -or $snapshot.memory_policy -notin @('economy','normal') -or $snapshot.renderer -notin @('gl_compatibility','forward_plus')){throw 'Invalid benchmark snapshot.'}
  $Quality=[int]$snapshot.quality;$MemoryPolicy=[string]$snapshot.memory_policy;$Renderer=[string]$snapshot.renderer
}
$exe=Join-Path $PSScriptRoot 'OathOfIron.exe'
if(-not (Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Place this script beside OathOfIron.exe.'}
New-Item -ItemType Directory -Force -Path $OutputRoot|Out-Null
$root=(Resolve-Path -LiteralPath $OutputRoot).Path
function Try-Cim([string]$class,[string[]]$properties){try{Get-CimInstance -ClassName $class -ErrorAction Stop | Select-Object -Property $properties}catch{$null}}
$os=Try-Cim 'Win32_OperatingSystem' @('Caption','Version','BuildNumber','TotalVisibleMemorySize','FreePhysicalMemory')
$cpu=Try-Cim 'Win32_Processor' @('Name','NumberOfCores','NumberOfLogicalProcessors')
$gpu=Try-Cim 'Win32_VideoController' @('Name','DriverVersion','VideoProcessor','CurrentHorizontalResolution','CurrentVerticalResolution','CurrentRefreshRate')
$hw=[ordered]@{computer_os=$os;processor=$cpu;graphics_adapters=$gpu;hardware_vram_capacity_bytes=$null;memory_note='Win32_OperatingSystem memory fields are KiB. WorkingSet64 and PrivateMemorySize64 are actual per-process Windows counters. AdapterRAM deliberately not used: WMI reports a limited field.';quality=$Quality;memory_profile=$MemoryPolicy;renderer=$Renderer;samples_per_view=$Samples;runs=$Runs;headless_diagnostic=[bool]$HeadlessDiagnostic;scenes=$Scenes;started_local=(Get-Date).ToString('o');requested_snapshot=$snapshot}
$hw|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $root 'hardware.json') -Encoding UTF8
Write-Host "Game benchmark: $Runs run(s), $Samples samples per viewpoint. Close other copies of the game; do not resize the window during testing. The script does not change Windows settings or saves."
foreach($i in 1..$Runs){
  $dir=Join-Path $root ('run-{0:00}' -f $i);New-Item -ItemType Directory -Force -Path $dir|Out-Null
  $args=@('--rendering-method',$Renderer,'--','--benchmark',("--bench-quality=$Quality"),("--memory-profile=$MemoryPolicy"),("--bench-samples=$Samples"),("--bench-run-id=$RunIdPrefix-$i"),('"--bench-output='+$dir+'"'))
  if($snapshot){
    $args=@('--rendering-method',$Renderer,'--resolution',("{0}x{1}" -f $snapshot.width,$snapshot.height),$(if($snapshot.fullscreen){'--fullscreen'}else{'--windowed'}),'--','--benchmark',("--bench-snapshot=$SnapshotBase64"),("--bench-samples=$Samples"),("--bench-run-id=$RunIdPrefix-$i"),('"--bench-output='+$dir+'"'))
  }
  if($Scenes){$args+=("--bench-scenes=$Scenes")}
  if($HeadlessDiagnostic){$args=@('--headless','--fixed-fps','60')+$args}
  $p=Start-Process -FilePath $exe -ArgumentList $args -PassThru
  $rows=[System.Collections.Generic.List[object]]::new();$sw=[System.Diagnostics.Stopwatch]::StartNew();$last=$null
  while(-not $p.HasExited){
    try{$p.Refresh();if(-not $p.HasExited){$last=[pscustomobject]@{elapsed_ms=$sw.ElapsedMilliseconds;working_set_bytes=$p.WorkingSet64;private_bytes=$p.PrivateMemorySize64;peak_working_set_bytes=$p.PeakWorkingSet64;cpu_total_ms=$p.TotalProcessorTime.TotalMilliseconds};$rows.Add($last)}}catch{}
    Start-Sleep -Milliseconds 500
  }
  $p.WaitForExit();$code=$p.ExitCode
  $rows|Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath (Join-Path $dir 'windows-process.csv')
  $stats=[ordered]@{exit_code=$code;elapsed_ms=$sw.ElapsedMilliseconds;samples=$rows.Count;peak_sample_working_set_bytes=if($rows.Count){($rows|Measure-Object working_set_bytes -Maximum).Maximum}else{$null};peak_reported_working_set_bytes=if($rows.Count){($rows|Measure-Object peak_working_set_bytes -Maximum).Maximum}else{$null};peak_sample_private_bytes=if($rows.Count){($rows|Measure-Object private_bytes -Maximum).Maximum}else{$null};last_sample_working_set_bytes=if($last){$last.working_set_bytes}else{$null};sampled_cpu_total_ms=if($last){$last.cpu_total_ms}else{$null};mean_cpu_percent_of_logical_capacity=if($last -and $last.elapsed_ms -gt 0){100.0*$last.cpu_total_ms/($last.elapsed_ms*[Environment]::ProcessorCount)}else{$null};method='Actual Windows Process properties sampled at 500 ms; peaks for private bytes are sampled estimates; not GPU dedicated/shared memory. No working-set trimming.'}
  $stats|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $dir 'windows-process-summary.json') -Encoding UTF8
  if($code -ne 0 -or -not(Test-Path -LiteralPath (Join-Path $dir 'summary.json'))){throw "Benchmark run $i failed or did not produce summary.json. Diagnostics retained: $dir"}
  Write-Host "Completed run $i / $Runs : $dir"
}
Write-Host "Results saved: $root"
