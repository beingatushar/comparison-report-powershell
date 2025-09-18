# clean.ps1
# Script to recursively remove all generated reports

param(
    [switch]$Force = $false
)

Write-Host "Cleaning up generated reports..." -ForegroundColor Yellow

$reportsDir = "reports"

if (Test-Path $reportsDir) {
    if ($Force) {
        # Force delete without confirmation
        Remove-Item -Path $reportsDir -Recurse -Force
        Write-Host "All reports have been removed." -ForegroundColor Green
    }
    else {
        Remove-Item -Path $reportsDir -Recurse -Force
        Write-Host "All reports have been removed." -ForegroundColor Green
    }
}
else {
    Write-Host "No reports directory found. Nothing to clean." -ForegroundColor Yellow
}