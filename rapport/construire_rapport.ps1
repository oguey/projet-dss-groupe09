# Imprime en PDF, avec Edge sans fenêtre, les pages HTML produites par
# construire_rapport.py, et compte les pages du corps (limite du sujet : 12
# pages hors annexes).
$ErrorActionPreference = "Stop"
$edge = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
$dossier = Join-Path $PSScriptRoot "livrable"
$profil = Join-Path $env:TEMP "edge_rapport09"
foreach ($p in @(@("rapport_final.html", "rapport_final_groupe09.pdf"), @("rapport_corps.html", "corps.pdf"))) {
  $src = ([Uri](Join-Path $dossier $p[0])).AbsoluteUri
  $pdf = Join-Path $dossier $p[1]
  Remove-Item $pdf -ErrorAction SilentlyContinue
  $a = @("--headless=new", "--disable-gpu", "--no-pdf-header-footer", "--user-data-dir=$profil",
         "--allow-file-access-from-files", "--print-to-pdf=$pdf", $src)
  Start-Process $edge -ArgumentList $a -Wait -WindowStyle Hidden
}
function Get-NombrePages($f) {
  ([regex]::Matches([IO.File]::ReadAllText($f, [Text.Encoding]::GetEncoding(28591)), "/Type\s*/Page[^s]")).Count
}
$corps = Get-NombrePages (Join-Path $dossier "corps.pdf")
$total = Get-NombrePages (Join-Path $dossier "rapport_final_groupe09.pdf")
Remove-Item (Join-Path $dossier "corps.pdf")
"Pages : $corps hors annexes (limite 12), $total au total"
