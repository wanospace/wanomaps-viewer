<#
.SYNOPSIS
  Register the portable Flutter / JDK / Android SDK installs (C:\src\...) for the current user.
  No admin rights needed; safe to run repeatedly.
#>
param(
    [string]$Flutter = "C:\src\flutter",
    [string]$Jdk = "C:\src\jdk21",  # maplibre_gl 0.28 requires Java 21
    [string]$AndroidSdk = "C:\src\android-sdk"
)
$ErrorActionPreference = "Stop"

function Set-UserVar($name, $value) {
    [Environment]::SetEnvironmentVariable($name, $value, "User")
    Set-Item -Path "env:$name" -Value $value
}

Set-UserVar "JAVA_HOME" $Jdk
Set-UserVar "ANDROID_HOME" $AndroidSdk
Set-UserVar "ANDROID_SDK_ROOT" $AndroidSdk

$add = @("$Flutter\bin", "$Jdk\bin", "$AndroidSdk\cmdline-tools\latest\bin", "$AndroidSdk\platform-tools")
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$parts = @($userPath -split ";" | Where-Object { $_ })
foreach ($dir in $add) { if ($parts -notcontains $dir) { $parts += $dir } }
[Environment]::SetEnvironmentVariable("Path", ($parts -join ";"), "User")
$env:Path = ($add + ($env:Path -split ";")) -join ";"

Write-Host "JAVA_HOME=$Jdk"
Write-Host "ANDROID_HOME=$AndroidSdk"
Write-Host "Added to user PATH: $($add -join ', ')"
Write-Host "Open a new terminal (or restart VS Code / QGIS) to pick up the changes."
