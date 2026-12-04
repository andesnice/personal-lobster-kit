param([switch]$NoOpen,[switch]$SkipSync,[string]$Root=(Join-Path $env:LOCALAPPDATA 'PersonalLobsterMemory'))
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$vault=Join-Path $Root 'local-vault'
if(Test-Path (Join-Path $Root 'connection.json')){$vault=Join-Path $Root 'repository/vault'}
$runner=Join-Path $PSScriptRoot 'memory.ps1'
$script:worker=$null
$token=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
$listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0)
$listener.Start()
$port=$listener.LocalEndpoint.Port
$origin='http://127.0.0.1:'+$port
function Parse-RequestHeader([string]$rawHeader) {
    # Avoid String.Split overload resolution differences in Windows PowerShell/.NET Framework.
    $lines=[regex]::Split($rawHeader,"`r`n")
    $requestParts=@($lines[0] -split ' ',3)
    if($requestParts.Count -ne 3){throw 'Invalid HTTP request line'}
    $parsedHeaders=@{}
    foreach($line in $lines[1..($lines.Count-1)]){
        if($line.Length -eq 0){continue}
        $separator=$line.IndexOf(':')
        if($separator -le 0){throw 'Invalid HTTP header'}
        $name=$line.Substring(0,$separator).Trim().ToLowerInvariant()
        if($parsedHeaders.ContainsKey($name)){throw 'Duplicate HTTP header'}
        $parsedHeaders[$name]=$line.Substring($separator+1).Trim()
    }
    return @{Parts=$requestParts;Headers=$parsedHeaders}
}
function Start-Update {
    if($script:worker){$script:worker.Refresh();if(!$script:worker.HasExited){return}}
    if(!(Test-Path $runner)){throw 'Updater not installed. Run START.bat first.'}
    $processArgs=@{FilePath='powershell.exe';ArgumentList=@('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',('"'+$runner+'"'),'-Action','Update','-Quiet','-Root',('"'+$Root+'"'));PassThru=$true}
    if($env:OS -eq 'Windows_NT'){$processArgs.WindowStyle='Hidden'}
    $script:worker=Start-Process @processArgs
}
function Read-Data {
    $notes=@()
    if(Test-Path $vault){
        foreach($f in @(Get-ChildItem -LiteralPath $vault -Recurse -File -Filter '*.md'|Sort-Object FullName)){
            $rel=$f.FullName.Substring($vault.Length).TrimStart([char[]]@('/','\')).Replace('\','/')
            if($rel -match '(^|/)\.' -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){continue}
            $title=$f.BaseName
            if($title -in @('SKILL','README','PITFALLS','DESIGN')){$title=$f.Directory.Name+' · '+$title}
            $category='總覽';if($rel.StartsWith('文件/')){$category=$rel.Split('/')[1]}
            $notes+=@{title=$title;path=$rel;category=$category;body=[IO.File]::ReadAllText($f.FullName);uri=('obsidian://open?path='+[Uri]::EscapeDataString($f.FullName))}
        }
    }
    $state=$null;$sf=Join-Path $Root 'sync-status.json'
    if(Test-Path $sf){try{$state=Get-Content $sf -Raw -Encoding UTF8|ConvertFrom-Json}catch{$state=@{status='error';detail='同步狀態暫時無法讀取，稍後會再試。'}}}
    $busy=$false;if($script:worker){$script:worker.Refresh();$busy=!$script:worker.HasExited}
    return (ConvertTo-Json -InputObject @{notes=@($notes);state=$state;localMode=(!(Test-Path (Join-Path $Root 'connection.json')));preview=$false;syncing=$busy;generatedAt=(Get-Date).ToString('o')} -Depth 8 -Compress)
}
$html=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'dashboard.html')).Replace('__MEMORY_DATA__','{"notes":[],"state":null,"preview":false}')
Write-Host 'Memory UI is running locally. Keep this window open; closing it stops the UI connection, not your notes. No scheduler is installed.'
Write-Host $origin
if(!$SkipSync -and (Test-Path (Join-Path $Root 'connection.json'))){try{Start-Update}catch{Write-Host 'Initial update could not start; retained notes remain readable.'}}
if(!$NoOpen){Start-Process ($origin+'/#'+$token)}else{Write-Host ('TEST-TOKEN: '+$token)}
try {
 while($true){
    $client=$listener.AcceptTcpClient();$stream=$null;$phase='read-request'
    try{
        $client.ReceiveTimeout=3000;$client.SendTimeout=10000;$stream=$client.GetStream()
        $header=New-Object Text.StringBuilder
        while($header.Length -lt 8192){$b=$stream.ReadByte();if($b -lt 0){throw 'Incomplete request'};[void]$header.Append([char]$b);if($header.ToString().EndsWith("`r`n`r`n")){break}}
        if(!$header.ToString().EndsWith("`r`n`r`n")){throw 'Request headers too large'}
        $phase='parse-headers'
        $request=Parse-RequestHeader $header.ToString()
        $parts=$request.Parts;$headers=$request.Headers
        $phase='route-request'
        $status='200 OK';$type='application/json; charset=utf-8';$body='{}'
        $validHost=$headers.ContainsKey('host') -and $headers['host'] -eq ('127.0.0.1:'+$port)
        $validOrigin=(!$headers.ContainsKey('origin')) -or $headers['origin'] -eq $origin
        $validToken=$headers.ContainsKey('x-memory-token') -and $headers['x-memory-token'] -ceq $token
        if(!$validHost -or !$validOrigin){$status='403 Forbidden'}
        elseif($parts[0] -eq 'GET' -and $parts[1] -eq '/'){$type='text/html; charset=utf-8';$body=$html}
        elseif(!$validToken){$status='403 Forbidden'}
        elseif($parts[0] -eq 'GET' -and $parts[1] -eq '/api/data'){$body=Read-Data}
        elseif($parts[0] -eq 'POST' -and $parts[1] -eq '/api/update'){
            try{Start-Update;$body='{"accepted":true}';$status='202 Accepted'}catch{$status='500 Internal Server Error';$body='{"error":"無法啟動更新，請使用 UPDATE.bat。"}'}
        }else{$status='404 Not Found'}
        $phase='write-response'
        $bytes=[Text.Encoding]::UTF8.GetBytes($body)
        $response="HTTP/1.1 $status`r`nContent-Type: $type`r`nContent-Length: $($bytes.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'`r`nConnection: close`r`n`r`n"
        $head=[Text.Encoding]::ASCII.GetBytes($response);$stream.Write($head,0,$head.Length);$stream.Write($bytes,0,$bytes.Length)
    }catch{
        # No request contents, headers or launch token are logged.
        $safeMessage=$_.Exception.Message.Replace($token,'[redacted]')
        $diagnostic=('UI error ['+$phase+'] line '+$_.InvocationInfo.ScriptLineNumber+': '+$safeMessage)
        Write-Host $diagnostic -ForegroundColor Yellow
        try{New-Item -ItemType Directory -Force $Root|Out-Null;$diagnostic|Set-Content (Join-Path $Root 'ui-error.log') -Encoding UTF8}catch{}
        if($stream){try{$err=[Text.Encoding]::ASCII.GetBytes("HTTP/1.1 500 Internal Server Error`r`nContent-Length: 0`r`nConnection: close`r`n`r`n");$stream.Write($err,0,$err.Length)}catch{}}
    }finally{if($stream){$stream.Dispose()};$client.Dispose()}
 }
}finally{$listener.Stop()}
