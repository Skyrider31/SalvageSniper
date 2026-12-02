[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Version,

    [Parameter(Mandatory = $false, Position = 1)]
    [string]$Message
)

$ErrorActionPreference = "Stop"

# Ensure we run from the script's directory (addon root)
Set-Location -Path $PSScriptRoot

# 1. Validate version tag format (must start with 'v', e.g., v1.0.0)
if ($Version -notmatch '^v\d+\.\d+\.\d+([-.][0-9A-Za-z.-]+)?$') {
    Write-Error "Invalid version format '$Version'. Expected a tag starting with 'v' (e.g., v1.0.0 or v1.0.1)."
    exit 1
}

# 2. Verify Git repository and 'origin' remote
git rev-parse --is-inside-work-tree 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Error "Current directory is not a Git repository."
    exit 1
}

$originUrl = git remote get-url origin 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($originUrl)) {
    Write-Error "Remote 'origin' is not configured. Add it first with: git remote add origin <URL>"
    exit 1
}

# 3. Ensure tag does not already exist
git rev-parse -q --verify "refs/tags/$Version" 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) {
    Write-Error "Tag '$Version' already exists locally."
    exit 1
}

# Default commit message if not provided
if ([string]::IsNullOrWhiteSpace($Message)) {
    $Message = "Release $Version"
}

# 4. Stage and commit local changes if any exist
$status = git status --porcelain
if (-not [string]::IsNullOrWhiteSpace($status)) {
    Write-Host "Local changes detected. Staging and committing..." -ForegroundColor Cyan
    git add .
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to stage files with 'git add .'."
        exit 1
    }

    git commit -m "$Message"
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to commit changes."
        exit 1
    }
} else {
    Write-Host "Working tree clean. Skipping commit." -ForegroundColor Yellow
}

# 5. Create annotated tag
Write-Host "Creating annotated tag $Version..." -ForegroundColor Cyan
git tag -a $Version -m "Release $Version"
if ($LASTEXITCODE -ne 0) {
    Write-Error "Failed to create tag '$Version'."
    exit 1
}

# 6. Push main branch and tag to origin
Write-Host "Pushing branch 'main' to origin..." -ForegroundColor Cyan
git push origin main
if ($LASTEXITCODE -ne 0) {
    Write-Error "Failed to push 'main' to origin."
    exit 1
}

Write-Host "Pushing tag '$Version' to origin..." -ForegroundColor Cyan
git push origin $Version
if ($LASTEXITCODE -ne 0) {
    Write-Error "Failed to push tag '$Version' to origin."
    exit 1
}

Write-Host "Release $Version successfully pushed to origin ($originUrl)!" -ForegroundColor Green
