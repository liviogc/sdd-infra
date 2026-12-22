$envVars = @{}
Get-Content ".env" | ForEach-Object {
    if ($_ -match "^\s*([^#][^=]+?)\s*=\s*(.*)\s*$") {
        $envVars[$matches[1]] = $matches[2].Trim('"').Trim("'")
    }
}
$key = $envVars["LITELLM_MASTER_KEY"]
$port = 4000
$endpoint = "http://127.0.0.1:" + $port + "/v1/chat/completions"

foreach ($m in @("muse-glimmer-1.5", "qwen4-35b-a3b", "ternary-bonsai-2.5-27b")) {
    Write-Host "Testando $m via $endpoint ..." -ForegroundColor Yellow
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $body = @{
        model = $m
        max_tokens = 32
        messages = @(@{ role = "user"; content = "Reply only: OK" })
    }
    if ($m -ne "ternary-bonsai-2.5-27b") { $body["reasoning_effort"] = "low" }

    try {
        $res = Invoke-RestMethod -Uri $endpoint `
            -Headers @{ Authorization = "Bearer $key"; "Content-Type" = "application/json" } `
            -Method Post -Body ($body | ConvertTo-Json -Depth 4) -TimeoutSec 600
        $sw.Stop()
        Write-Host "[OK] $m em $([math]::Round($sw.Elapsed.TotalSeconds, 1))s -> $($res.choices[0].message.content.Trim())" -ForegroundColor Green
    } catch {
        $sw.Stop()
        Write-Host "[ERRO] $m apos $([math]::Round($sw.Elapsed.TotalSeconds, 1))s -> $($_.Exception.Message)" -ForegroundColor Red
    }
}
