# Lista de Apps de Terceiros / OEM (WinScript) - MODO SIMULACAO SEGURA
$packages = @(
    "*ACGMediaPlayer*",
    "*ActiproSoftwareLLC*",
    "*AdobePhotoshopExpress*",
    "*BubbleWitch3Saga*",
    "*CandyCrush*",
    "*DropboxOEM*",
    "*Duolingo-LearnLanguagesforFree*",
    "*EclipseManager*",
    "*Facebook*",
    "*Flipboard*",
    "*HiddenCity*",
    "*Hulu*",
    "*ClearChannelRadioDigital.iHeartRadio*",
    "*LinkedInForWindows*",
    "*McAfee*",
    "*Netflix*",
    "*OneCalendar*",
    "*PandoraMediaInc*",
    "*RandomSaladGamesLLC*",
    "*Royal Revolt*",
    "*ShazamEntertainmentLtd.Shazam*",
    "*Speed Test*",
    "*SpotifyAB.SpotifyMusic*",
    "*Sway*",
    "*Twitter*",
    "*Viber*",
    "*Wunderlist*"
)

Write-Host "[TESTE DE SIMULACAO - APPS TERCEIROS / OEM] Total recebido: $($packages.Count) pacote(s)" -ForegroundColor Yellow
foreach ($pkg in $packages) {
    Write-Host "  [OK - SIMULADO] Seria removido: $pkg" -ForegroundColor Cyan
}
