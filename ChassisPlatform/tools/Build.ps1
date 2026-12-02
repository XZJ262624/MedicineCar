param(
    [string]$CompilerRoot = 'E:\ti\ccs2020\ccs\tools\compiler\ti-cgt-armllvm_4.0.3.LTS',
    [string]$SdkRoot = 'E:\ti\mspm0_sdk_2_11_00_07',
    [string]$SysConfigRoot = 'E:\ti\sysconfig_1.28.0'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
. (Join-Path $project '..\tools\History.Common.ps1')
Initialize-HistoryTools
$build = Assert-ProjectOutput (Join-Path $project 'build')
$generated = Assert-ProjectOutput (Join-Path $build 'syscfg')
$objects = Assert-ProjectOutput (Join-Path $build 'obj')
foreach ($dir in @($build,$generated,$objects)) { [void][IO.Directory]::CreateDirectory($dir) }
# Reject aliases/hard links in all existing outputs before tools overwrite them.
Get-ChildItem -LiteralPath $build -Force -Recurse | ForEach-Object { [void](Assert-ProjectOutput $_.FullName) }
$log = Assert-ProjectOutput (Join-Path $build 'build.log')
[IO.File]::WriteAllText($log, '')
function Invoke-BuildTool([string]$Executable, [string[]]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Executable
    $info.WorkingDirectory = $project
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($arg in $Arguments) { [void]$info.ArgumentList.Add($arg) }
    $process = [Diagnostics.Process]::Start($info)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $output = $stdout.GetAwaiter().GetResult() + $stderr.GetAwaiter().GetResult()
    [IO.File]::AppendAllText($log, "$Executable $($Arguments -join ' ')`n$output`n")
    if ($output.Trim()) { Write-Host $output.TrimEnd() }
    if ($process.ExitCode -ne 0) { throw "Build tool failed ($($process.ExitCode)); see $log" }
    $process.Dispose()
}
$compiler = Join-Path $CompilerRoot 'bin\tiarmclang.exe'
Invoke-BuildTool (Join-Path $SysConfigRoot 'nodejs\node.exe') @(
    (Join-Path $SysConfigRoot 'dist\cli.js'), '--script', (Join-Path $project 'main.syscfg'),
    '-o', $generated, '-s', (Join-Path $SdkRoot '.metadata\product.json'),
    '-d', 'MSPM0G351X', '-p', 'LQFP-64(PM)', '-r', 'Default', '--context', 'system', '--compiler', 'ticlang')
$common = @('-march=thumbv6m','-mcpu=cortex-m0plus','-mfloat-abi=soft','-mlittle-endian','-mthumb','-O0','-g', '-Wall',
    ('@' + (Join-Path $generated 'device.opt')))
foreach ($include in @($project,$generated,(Join-Path $SdkRoot 'source'),(Join-Path $SdkRoot 'source\third_party\CMSIS\Core\Include')) +
    @('Application','Algorithm','Driver','Hardware','System' | ForEach-Object { Join-Path $project $_ })) {
    $common += @('-I',$include)
}
$sources = @(Get-Item -LiteralPath (Join-Path $project 'main.c'))
foreach ($dir in @('Application','Algorithm','Driver','Hardware','System')) {
    $sources += @(Get-ChildItem -LiteralPath (Join-Path $project $dir) -Filter '*.c')
}
$sources += @(Get-ChildItem -LiteralPath $generated -Filter '*.c')
$startup = Join-Path $SdkRoot 'source\ti\devices\msp\m0p\startup_system_files\ticlang\startup_mspm0g351x_ticlang.c'
if (-not ($sources.Name -match '^startup_')) { $sources += Get-Item -LiteralPath $startup }
$objectPaths = @()
foreach ($source in $sources) {
    $name = $source.FullName.Replace($project, '').TrimStart('\').Replace('\','_').Replace(':','_')
    if ($source.FullName -eq $startup) { $name = 'startup.c' }
    $object = Assert-ProjectOutput (Join-Path $objects ($name + '.o'))
    Write-Host "Compile $($source.Name)"
    Invoke-BuildTool $compiler ($common + @('-c',$source.FullName,'-o',$object))
    $objectPaths += $object
}
$firmware = Assert-ProjectOutput (Join-Path $build 'MedicineCar_ChassisPlatform.out')
$map = Assert-ProjectOutput (Join-Path $build 'MedicineCar_ChassisPlatform.map')
Invoke-BuildTool $compiler (@('-march=thumbv6m','-mcpu=cortex-m0plus','-mfloat-abi=soft','-mthumb','-o',$firmware) + $objectPaths + @(
    '-Wl,--rom_model', '-Wl,--heap_size=0', "-Wl,-m=$map",
    ('-Wl,-i' + $generated), ('-Wl,-i' + (Join-Path $SdkRoot 'source')),
    ('-Wl,-i' + (Join-Path $CompilerRoot 'lib')), '-Wl,-ldevice.cmd.genlibs', '-Wl,-llibc.a',
    (Join-Path $project 'platform_linker.cmd')))
Write-Host "BUILD PASSED: $firmware"
