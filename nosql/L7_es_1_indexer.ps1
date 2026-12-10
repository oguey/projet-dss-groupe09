# =====================================================================
# Projet Data Storage Systems · groupe 09 · Cinéma indépendant
# L7 · Elasticsearch · 1/2 : index des séances (recherche du site web)
#
#   powershell -ExecutionPolicy Bypass -File L7_es_1_indexer.ps1
#
# Prérequis : conteneur elasticsearch du kit (profil elasticsearch), export du
# script 28 et fichiers L7_es_*.json copiés dans C:\bdd-kit\donnees\films\groupe_09.
# Rejouable : l'index seances est supprimé puis recréé.
# =====================================================================
param([string]$Dossier = "C:\bdd-kit\donnees\films\groupe_09")
$ES = "http://localhost:9200"
[Console]::OutputEncoding = [Text.Encoding]::UTF8

curl.exe -s -X DELETE "$ES/seances" | Out-Null
$c = curl.exe -s -X PUT "$ES/seances" -H "Content-Type: application/json" --data-binary "@$Dossier\L7_es_1_index.json" | ConvertFrom-Json
"Index cree : $($c.acknowledged)"

$b = curl.exe -s -X POST "$ES/seances/_bulk?refresh=true" -H "Content-Type: application/x-ndjson" --data-binary "@$Dossier\seances_es.ndjson" | ConvertFrom-Json
"Chargement _bulk : $($b.items.Count) documents, erreurs = $($b.errors), $($b.took) ms"
"Documents dans l'index : " + (curl.exe -s "$ES/seances/_count" | ConvertFrom-Json).count

# Ce que l'analyseur fait du libellé d'une catégorie et de la saisie d'un internaute
foreach ($t in @("avant-première", "avant premiere", "Ciné-club")) {
  $corps = @{ analyzer = "francais_sans_accent"; text = $t } | ConvertTo-Json -Compress
  [IO.File]::WriteAllText("$env:TEMP\analyse.json", $corps, (New-Object Text.UTF8Encoding $false))
  $a = curl.exe -s -X POST "$ES/seances/_analyze" -H "Content-Type: application/json" --data-binary "@$env:TEMP\analyse.json" | ConvertFrom-Json
  "  '$t' -> " + (($a.tokens | ForEach-Object { $_.token }) -join ", ")
}
