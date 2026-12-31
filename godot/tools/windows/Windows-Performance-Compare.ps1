param(
  [ValidateSet('auto','gl_compatibility','forward_plus')][string]$Renderer='auto',
  [ValidateRange(100,4000)][int]$Samples=120,
  [ValidateRange(1,5)][int]$Runs=3,
  [ValidatePattern('^[a-z0-9,-]*$')][string]$Scenes='street,market,tavern,church-hall,forge-interior,merchant',
  [switch]$HeadlessDiagnostic,
  [switch]$NoOpenFolder,
  [string]$OutputRoot=''
)
$ErrorActionPreference='Stop'
$exe=Join-Path $PSScriptRoot 'OathOfIron.exe'
$helper=Join-Path $PSScriptRoot 'Windows-Performance-Test.ps1'
if(-not (Test-Path -LiteralPath $exe -PathType Leaf)){throw 'Place the comparison beside OathOfIron.exe.'}
if(-not (Test-Path -LiteralPath $helper -PathType Leaf)){throw 'Windows-Performance-Test.ps1 is required beside this file.'}
$pairId='pair-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+$PID
if(-not $OutputRoot){$OutputRoot=Join-Path (Join-Path $PSScriptRoot 'Benchmarks') $pairId}
New-Item -ItemType Directory -Force -Path $OutputRoot|Out-Null
$root=(Resolve-Path -LiteralPath $OutputRoot).Path
$snapshotPath=Join-Path $root 'selected-settings.json'
# Ask the actual game to export its saved settings, including custom controls,
# without loading the scene or changing any config/save file.
$exportArgs=@('--headless','--',('"--bench-export-snapshot='+$snapshotPath+'"'),("--bench-export-renderer=$Renderer"))
$export=Start-Process -FilePath $exe -ArgumentList $exportArgs -PassThru -Wait
if($export.ExitCode -ne 0 -or -not(Test-Path -LiteralPath $snapshotPath -PathType Leaf)){throw 'Could not export selected settings. Use the updated build.'}
$snapshot=Get-Content -LiteralPath $snapshotPath -Raw -Encoding UTF8|ConvertFrom-Json
if($snapshot.version -ne 1 -or $snapshot.renderer -notin @('gl_compatibility','forward_plus') -or ($Renderer -ne 'auto' -and $snapshot.renderer -ne $Renderer)){throw 'Invalid or mismatched settings snapshot.'}
$Renderer=[string]$snapshot.renderer
# A fixed benchmark policy for both samples. Does not persist the cap or VSync.
$snapshot.respect_display=$false
$started=(Get-Date).ToString('o')
Write-Host "Normal / Economy comparison: quality=$($snapshot.quality), profile=$($snapshot.profile), renderer=$Renderer, $Runs pair(s), $Samples samples per view."
Write-Host 'The same graphics options are used for both modes. Keep both windows at the same size, close other copies of the game, do not use input during tests.'
function Encode-Snapshot([object]$s){[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($s|ConvertTo-Json -Compress -Depth 10)))}
function Read-Json([string]$f){if(-not(Test-Path -LiteralPath $f -PathType Leaf)){throw "Missing report: $f"};Get-Content -LiteralPath $f -Raw -Encoding UTF8|ConvertFrom-Json}
function Canonical([object]$x){if($null -eq $x){return 'null'};$x|ConvertTo-Json -Compress -Depth 12}
function Is-Software([object]$m){($m.software_renderer_detected -eq $true) -or ([string]$m.gpu -match 'llvmpipe|swiftshader|lavapipe|software|softpipe|warp|basic render')}
# Interleave independent Normal / Economy processes for each pair, rather
# than allowing 2 games to run together or measuring the parent process.
$all=[System.Collections.Generic.List[object]]::new()
$sceneRows=[System.Collections.Generic.List[object]]::new()
$keys=@('godot','mode','renderer','gpu','cpu_name','viewport','quality','startup_quality','graphics_profile','graphics_controls','room_streaming_requested','cinematic','effective_msaa_3d','native_game_physics','occlusion','frames_per_view','warmup_frames','scenario_names','display_policy','fps_limit_effective','vsync_effective','fullscreen_actual')
for($i=1;$i -le $Runs;$i++){
  $pairRoot=Join-Path $root ('pair-{0:00}' -f $i)
  New-Item -ItemType Directory -Force -Path $pairRoot|Out-Null
  $reports=@{};$process=@{}
  $order=if($i%2 -eq 1){@('normal','economy')}else{@('economy','normal')}
  foreach($mode in $order){
    $snapshot.memory_policy=$mode
    $encoded=Encode-Snapshot $snapshot
    $childDir=Join-Path $pairRoot $mode
    $parameters=@{SnapshotBase64=$encoded;Quality=[int]$snapshot.quality;MemoryPolicy=$mode;Renderer=$Renderer;Samples=$Samples;Runs=1;Scenes=$Scenes;OutputRoot=$childDir;RunIdPrefix="$pairId-$i-$mode"}
    if($HeadlessDiagnostic){$parameters.HeadlessDiagnostic=$true}
    & $helper @parameters
    $runDir=Join-Path $childDir 'run-01'
    $reports[$mode]=Read-Json (Join-Path $runDir 'summary.json')
    $process[$mode]=Read-Json (Join-Path $runDir 'windows-process-summary.json')
  }
  $n=$reports.normal;$e=$reports.economy;$a=$n.metadata;$b=$e.metadata
  $pn=$process.normal;$pe=$process.economy
  $reasons=[System.Collections.Generic.List[string]]::new()
  foreach($key in $keys){if((Canonical $a.$key) -ne (Canonical $b.$key)){$reasons.Add("Mismatch: $key")}}
  if($a.memory_policy -ne 'normal' -or $b.memory_policy -ne 'economy'){$reasons.Add('Actual memory policy mismatch.')}
  if($a.display_policy -ne 'uncapped benchmark' -or $b.display_policy -ne 'uncapped benchmark'){$reasons.Add('Display timing policy mismatch.')}
  if($pn.exit_code -ne 0 -or $pe.exit_code -ne 0 -or $pn.samples -le 0 -or $pe.samples -le 0){$reasons.Add('Missing successful process counter samples.')}
  $ns=@($n.scenarios);$es=@($e.scenarios)
  if($ns.Count -eq 0 -or $ns.Count -ne $es.Count){$reasons.Add('Missing or unmatched scenario count.')}
  $maxN=0.0;$maxE=0.0
  if($ns.Count -eq $es.Count){
    for($j=0;$j -lt $ns.Count;$j++){
      $x=$ns[$j];$y=$es[$j]
      if($x.name -ne $y.name -or $x.samples -ne $y.samples -or $x.samples -ne $a.frames_per_view -or -not $x.valid_view -or -not $y.valid_view -or -not $x.zone_matches -or -not $y.zone_matches -or -not $x.placement_matches -or -not $y.placement_matches -or $x.eye_requested -ne $y.eye_requested -or $x.target_requested -ne $y.target_requested -or $x.perspective -ne $y.perspective -or $x.actual_weather -ne $y.actual_weather -or $x.actual_hour -ne $y.actual_hour -or $x.actual_zone -ne $y.actual_zone -or $null -eq $x.wall_p95_ms -or $null -eq $y.wall_p95_ms -or $x.wall_p95_ms -le 0 -or $y.wall_p95_ms -le 0){
        $reasons.Add("Invalid or mismatched view: $($x.name)");continue
      }
      $p95n=[double]$x.wall_p95_ms;$p95e=[double]$y.wall_p95_ms
      $maxN=[Math]::Max($maxN,$p95n);$maxE=[Math]::Max($maxE,$p95e)
      $sceneRows.Add([pscustomobject]@{pair=$i;scenario=$x.name;normal_p95_ms=$p95n;economy_p95_ms=$p95e;economy_p95_change_pct=100*($p95e-$p95n)/$p95n;normal_mean_fps=$x.mean_fps;economy_mean_fps=$y.mean_fps;normal_allocator_bytes=$x.engine_static_memory_B;economy_allocator_bytes=$y.engine_static_memory_B})
    }
  }
  $comparable=($reasons.Count -eq 0)
  $hardware=$comparable -and ($a.mode -eq 'graphical') -and ($a.native_game_physics -eq $true) -and ($a.frames_per_view -ge 100) -and (-not (Is-Software $a)) -and (-not (Is-Software $b))
  $rssDelta=if($comparable -and $null -ne $pn.peak_sample_working_set_bytes -and $null -ne $pe.peak_sample_working_set_bytes){[long]$pe.peak_sample_working_set_bytes-[long]$pn.peak_sample_working_set_bytes}else{$null}
  $privateDelta=if($comparable -and $null -ne $pn.peak_sample_private_bytes -and $null -ne $pe.peak_sample_private_bytes){[long]$pe.peak_sample_private_bytes-[long]$pn.peak_sample_private_bytes}else{$null}
  $all.Add([pscustomobject]@{pair=$i;comparable=$comparable;hardware_frame_comparison=$hardware;reasons=@($reasons.ToArray());normal_peak_sample_working_set_bytes=$pn.peak_sample_working_set_bytes;economy_peak_sample_working_set_bytes=$pe.peak_sample_working_set_bytes;economy_minus_normal_working_set_bytes=$rssDelta;normal_peak_reported_working_set_bytes=$pn.peak_reported_working_set_bytes;economy_peak_reported_working_set_bytes=$pe.peak_reported_working_set_bytes;normal_peak_sample_private_bytes=$pn.peak_sample_private_bytes;economy_peak_sample_private_bytes=$pe.peak_sample_private_bytes;economy_minus_normal_private_bytes=$privateDelta;normal_worst_p95_ms=if($comparable){$maxN}else{$null};economy_worst_p95_ms=if($comparable){$maxE}else{$null};normal_counter_samples=$pn.samples;economy_counter_samples=$pe.samples})
}
$valid=@($all|Where-Object {$_.comparable}).Count -eq $Runs
$report=[ordered]@{pair_id=$pairId;started=$started;finished=(Get-Date).ToString('o');all_pairs_comparable=$valid;requested_renderer=$Renderer;requested_profile=$snapshot.profile;requested_quality=$snapshot.quality;headless_diagnostic=[bool]$HeadlessDiagnostic;samples_per_view=$Samples;pairs=$all.ToArray();notes='Working set and private bytes are sampled Windows Process properties. Working set includes resident shared pages; private bytes are not VRAM. Samples from the headless/software renderer are diagnostics, not hardware FPS. Same graphics, sequential processes, no automatic changes to settings; caches and thermals can differ.'}
$report|ConvertTo-Json -Depth 12|Set-Content -LiteralPath (Join-Path $root 'comparison.json') -Encoding UTF8
$sceneRows|Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath (Join-Path $root 'comparison-scenes.csv')
$all|Select-Object pair,comparable,hardware_frame_comparison,normal_peak_sample_working_set_bytes,economy_peak_sample_working_set_bytes,economy_minus_normal_working_set_bytes,normal_peak_sample_private_bytes,economy_peak_sample_private_bytes,economy_minus_normal_private_bytes,normal_worst_p95_ms,economy_worst_p95_ms|Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath (Join-Path $root 'comparison-process.csv')
$all|Format-Table -AutoSize pair,comparable,normal_peak_sample_working_set_bytes,economy_peak_sample_working_set_bytes,economy_minus_normal_working_set_bytes,normal_worst_p95_ms,economy_worst_p95_ms|Out-String|Set-Content -LiteralPath (Join-Path $root 'comparison.txt') -Encoding UTF8
Write-Host "Comparison saved: $root"
if(-not $NoOpenFolder){Invoke-Item -LiteralPath $root}
if(-not $valid){exit 2}
