param([ValidateSet('Setup','Connect','Update','Open','Status','Backup')][string]$Action='Setup',[switch]$Quiet,[string]$Root=(Join-Path $env:LOCALAPPDATA 'PersonalLobsterMemory'))
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:GhPath=$null
$env:GIT_TERMINAL_PROMPT='0'
$env:GH_PROMPT_DISABLED='1'
. (Join-Path $PSScriptRoot 'sync-core.ps1')
function Save-State([string]$status,[string]$detail,[string]$commit='') {
    $state=@{checkedAt=(Get-Date).ToString('o');status=$status;detail=$detail;commit=$commit}
    $file=Join-Path $Root 'sync-status.json'
    if(Test-Path $file){try{$old=Get-Content $file -Raw -Encoding UTF8|ConvertFrom-Json
        foreach($key in @('lastSuccess','lastGoodCommit')){if($old.PSObject.Properties.Name -contains $key){$state[$key]=$old.$key}}
    }catch{}}
    if($status -eq 'ok'){$state.lastSuccess=(Get-Date).ToString('o');$state.lastGoodCommit=$commit}
    $state|ConvertTo-Json|Set-Content $file -Encoding UTF8
}
function Load-Connection {
    $file=Join-Path $Root 'connection.json'
    if(!(Test-Path $file)){throw 'Local mode. Run CONNECT.bat to connect your own private GitHub repository.'}
    $c=Get-Content $file -Raw -Encoding UTF8|ConvertFrom-Json
    if($c.repository -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$' -or $c.repository -match '/\.{1,2}$'){throw 'Invalid repository configuration.'}
    return $c
}
function Check-Remote([string]$name) {
    $script:GhPath=(Get-Command gh -ErrorAction Stop).Source
    # Let users sign in locally; never request or collect a token.
    $oldPreference=$ErrorActionPreference
    try{$ErrorActionPreference='Continue';$output=@(& $script:GhPath api ('repos/'+$name) 2>&1);$code=$LASTEXITCODE}finally{$ErrorActionPreference=$oldPreference}
    if($code -ne 0){throw 'Cannot read repository. Run gh auth login on this computer and check access.'}
    $info=($output -join "`n")|ConvertFrom-Json
    if(!$info.private -or $info.default_branch -ne 'main' -or $info.full_name -ine $name){throw 'Use your private GitHub repository with default branch main. Nothing changed.'}
}
function Backup-Notes([string]$vault) {
    $dest=Join-Path $Root ('notes-backup-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
    $files=@(Get-ChildItem -LiteralPath $vault -Recurse -Force)
    if(@($files|Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count){throw 'Linked notes are not supported; backup stopped.'}
    New-Item -ItemType Directory $dest|Out-Null
    $manifest=@()
    foreach($file in @($files|Where-Object {!$_.PSIsContainer})){
        $rel=$file.FullName.Substring($vault.Length).TrimStart([char[]]@('/','\'))
        $target=Join-Path (Join-Path $dest 'notes') $rel
        New-Item -ItemType Directory -Force (Split-Path $target -Parent)|Out-Null
        $hash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        Copy-Item -LiteralPath $file.FullName -Destination $target
        if((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $hash -or (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $hash){throw 'Backup verification failed; originals preserved.'}
        $manifest+=@{path=$rel;sha256=$hash}
    }
    ConvertTo-Json -InputObject @($manifest) -Depth 4|Set-Content (Join-Path $dest 'backup-manifest.json') -Encoding UTF8
    Write-Host ('Verified backup: '+$dest)
    Write-Host 'Original files were not changed. Compare edits before updating; no automatic restore/reset.'
}
try {
    if($env:OS -ne 'Windows_NT'){throw 'Windows launcher only. Other platforms: see README.md.'}
    if(Test-Path $Root){if((Get-Item -LiteralPath $Root).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked data root refused.'}}
    New-Item -ItemType Directory -Force $Root|Out-Null
    $repo=Join-Path $Root 'repository'
    $connection=Join-Path $Root 'connection.json'
    $local=Join-Path $Root 'local-vault'
    if($Action -eq 'Status'){
        Write-Host ('Data folder: '+$Root)
        if(Test-Path $connection){Write-Host ('Repository: '+(Load-Connection).repository)}else{Write-Host 'Local mode; no GitHub sync and no scheduled task.'}
        if(Test-Path (Join-Path $Root 'sync-status.json')){Get-Content (Join-Path $Root 'sync-status.json')}
        exit 0
    }
    $lock=$null
    try{
        $lock=[IO.File]::Open((Join-Path $Root 'update.lock'),'OpenOrCreate','ReadWrite','None')
        if($Action -eq 'Setup'){
            if(!(Test-Path $local)){
                New-Item -ItemType Directory $local|Out-Null
                foreach($f in @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'vault') -File)){Copy-Item -LiteralPath $f.FullName -Destination $local}
            }
            Write-Host ('Local vault: '+$local)
            Write-Host 'Ready. No task, account, or Gateway configuration was changed.'
        }elseif($Action -eq 'Connect'){
            if(Test-Path $connection){throw 'Already connected. Use UPDATE.bat; connection was preserved.'}
            if(Test-Path $repo){throw 'Existing repository folder preserved. Inspect it before connecting.'}
            $name=Read-Host 'Your PRIVATE GitHub repository (owner/repository, branch main)'
            if($name -notmatch '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$' -or $name -match '/\.{1,2}$'){throw 'Invalid repository name.'}
            Check-Remote $name
            $remote='https://github.com/'+$name+'.git'
            $staging=Join-Path $Root ('download-'+[guid]::NewGuid().ToString('N'))
            Invoke-VaultGit $Root @('clone','--branch','main','--single-branch','--',$remote,$staging)|Out-Null
            if(!(Test-Path (Join-Path $staging 'vault') -PathType Container)){throw 'Repository needs a vault folder. Staging kept; local notes preserved.'}
            Sync-VaultRepository $staging $remote|Out-Null
            Move-Item -LiteralPath $staging -Destination $repo
            @{repository=$name}|ConvertTo-Json|Set-Content $connection -Encoding UTF8
            $commit=Invoke-VaultGit $repo @('rev-parse','HEAD')
            Save-State 'ok' 'Connected to your private GitHub repository.' $commit
            Write-Host 'Connected. Reopen DASHBOARD.bat to switch to the GitHub vault. Local vault was preserved.'
        }elseif($Action -eq 'Update'){
            $c=Load-Connection
            Check-Remote $c.repository
            $result=Sync-VaultRepository $repo ('https://github.com/'+$c.repository+'.git')
            Save-State 'ok' 'Updated from your private GitHub repository.' $result.Commit
            Write-Host ('Updated. Commit '+$result.Commit)
        }else{
            $vault=$local;if(Test-Path $connection){$vault=Join-Path $repo 'vault'}
            if(!(Test-Path $vault)){throw 'Run START.bat first.'}
            if($Action -eq 'Backup'){Backup-Notes $vault}else{Start-Process ('obsidian://open?path='+[Uri]::EscapeDataString($vault))}
        }
    }finally{if($lock){$lock.Dispose()}}
    exit 0
}catch{
    if($Action -eq 'Update' -and (Test-Path $Root)){Save-State 'error' $_.Exception.Message}
    if(!$Quiet){Write-Host ('STOPPED: '+$_.Exception.Message) -ForegroundColor Yellow}
    exit 1
}
