# test-models.ps1 — Sequential hot-swap and performance benchmark via LiteLLM (RTX 3090)

$ErrorActionPreference = "Stop"

# Read LITELLM_MASTER_KEY directly from .env if available, otherwise use fallback
$ApiKey = "3sEU1VGn5SbHnbBHkDxhp0hPEgB8qaND"
if (Test-Path ".\.env") {
    $envLine = Get-Content ".\.env" | Where-Object { $_ -match "^LITELLM_MASTER_KEY=" } | Select-Object -First 1
    if ($envLine) {
        $ApiKey = ($envLine -split "=", 2)[1].Trim()
    }
}

$Endpoint = "http://localhost:4000/v1/chat/completions"
$Headers = @{
    "Authorization" = "Bearer $ApiKey"
    "Content-Type"  = "application/json"
}

$Models = @(
    @{ Name = "muse-glimmer-1.5";       Context = "128k (DFlash)" },
    @{ Name = "qwen4-35b-a3b";          Context = "64k (MoE + Engram + MTP)" },
    @{ Name = "ternary-bonsai-2.5-27b"; Context = "262k (Ternary + MTP)" }
)

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " Sequential Hot-Swap Benchmark - RTX 3090 (24 GB) + Ryzen 9 7950X" -ForegroundColor Cyan
Write-Host "=================================================================`n" -ForegroundColor Cyan

$Results = @()

foreach ($m in $Models) {
    $modelName = $m.Name
    Write-Host "-> Loading and testing [$modelName] ($($m.Context))..." -ForegroundColor Yellow

    $Body = @{
        model       = $modelName
        messages    = @(
            @{ role = "system"; content = "You are a concise technical assistant." },
            @{ role = "user";   content = "Explain the Clean Architecture pattern in two short sentences." }
        )
        max_tokens  = 80
        temperature = 0.2
    } | ConvertTo-Json -Depth 5

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $resp = Invoke-RestMethod -Uri $Endpoint -Method Post -Headers $Headers -Body ([System.Text.Encoding]::UTF8.GetBytes($Body)) -TimeoutSec 300
        $sw.Stop()

        $elapsed   = [math]::Round($sw.Elapsed.TotalSeconds, 2)
        $promptTps = if ($resp.timings.prompt_per_second) { [math]::Round($resp.timings.prompt_per_second, 1) } else { "N/A" }
        $genTps    = if ($resp.timings.predicted_per_second) { [math]::Round($resp.timings.predicted_per_second, 1) } else { "N/A" }

        $specInfo = "N/A"
        if ($resp.timings.draft_n -and $resp.timings.draft_n -gt 0) {
            $accRate = [math]::Round(($resp.timings.draft_n_accepted / $resp.timings.draft_n) * 100, 0)
            $specInfo = "$($resp.timings.draft_n_accepted)/$($resp.timings.draft_n) ($accRate%)"
        }

        $answer = ($resp.choices[0].message.content -replace "`r`n|`n", " ").Trim()
        if ($answer.Length -gt 90) { $answer = $answer.Substring(0, 87) + "..." }

        Write-Host "   [OK] Total time (load + inference): ${elapsed}s | Prompt: ${promptTps} t/s | Generation: ${genTps} t/s | Speculative: $specInfo" -ForegroundColor Green
        Write-Host "   Response: $answer`n" -ForegroundColor Gray

        $Results += [PSCustomObject]@{
            Model          = $modelName
            Status         = "OK"
            TotalTime_s    = $elapsed
            Prompt_tps     = $promptTps
            Generation_tps = $genTps
            Speculative    = $specInfo
        }
    }
    catch {
        $sw.Stop()
        $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 2)
        $errMsg = $_.Exception.Message
        if ($_.ErrorDetails.Message) { $errMsg = $_.ErrorDetails.Message }

        Write-Host "   [ERROR] Failed after ${elapsed}s -> $errMsg`n" -ForegroundColor Red

        $Results += [PSCustomObject]@{
            Model          = $modelName
            Status         = "ERROR"
            TotalTime_s    = $elapsed
            Prompt_tps     = "-"
            Generation_tps = "-"
            Speculative    = "-"
        }
    }
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " Benchmark Summary" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan
$Results | Format-Table -AutoSize
