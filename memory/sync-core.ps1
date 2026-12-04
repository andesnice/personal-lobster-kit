Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Get-VaultGitAuthArgs {
    # No embedded path quotes: Windows PowerShell 5.1 reparses those incorrectly.
    # Resolve gh through the process-local PATH instead; never alter global helpers.
    if ($script:GhPath) { return @('-c','credential.helper=','-c','credential.helper=!gh auth git-credential') }
    return @()
}
function Invoke-VaultGit {
    param([string]$Repository, [string[]]$GitArgs)
    $auth = @(Get-VaultGitAuthArgs)
    $oldPath = $env:PATH
    if ($script:GhPath) { $env:PATH = (Split-Path $script:GhPath -Parent) + [IO.Path]::PathSeparator + $env:PATH }
    $oldPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& git @auth -C $Repository @GitArgs 2>&1)
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPreference; $env:PATH = $oldPath }
    if ($code -ne 0) { throw "git $($GitArgs[0]) failed: $($output -join ' ')" }
    return ($output -join "`n").Trim()
}
function Sync-VaultRepository {
    param([string]$Repository,[string]$ExpectedRemote)
    if (!(Test-Path (Join-Path $Repository '.git'))) { throw 'Not an installed Git checkout.' }
    $origin = Invoke-VaultGit $Repository @('remote','get-url','origin')
    if ($origin -ne $ExpectedRemote) { throw 'Remote URL mismatch. Nothing updated.' }
    if ((Invoke-VaultGit $Repository @('branch','--show-current')) -ne 'main') { throw 'Expected main branch. Nothing updated.' }
    if (Invoke-VaultGit $Repository @('status','--porcelain','--untracked-files=all')) { throw 'Local changes found. Preserve them before updating. No files overwritten.' }
    Invoke-VaultGit $Repository @('fetch','--no-tags','origin','main') | Out-Null
    Invoke-VaultGit $Repository @('merge-base','--is-ancestor','HEAD','refs/remotes/origin/main') | Out-Null
    $before = Invoke-VaultGit $Repository @('rev-parse','HEAD')
    Invoke-VaultGit $Repository @('merge','--ff-only','--no-edit','refs/remotes/origin/main') | Out-Null
    if (Invoke-VaultGit $Repository @('status','--porcelain','--untracked-files=all')) { throw 'Checkout incomplete or local changes appeared. Inspect files; not marked successful.' }
    $after = Invoke-VaultGit $Repository @('rev-parse','HEAD')
    return @{Before=$before; Commit=$after; Changed=($before -ne $after)}
}
