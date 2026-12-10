# =====================================================================
# Projet Data Storage Systems · groupe 09 · Cinéma indépendant
# L7 · Elasticsearch · 2/2 : recherche d'un internaute
#
#   powershell -ExecutionPolicy Bypass -File L7_es_2_rechercher.ps1
#
# Saisie « avant premiere à metz » (sans accent sur premiere, sans tiret), séances de décembre
# 2026 à partir du 10, avec des places libres ; facettes par ville et catégorie.
# Requête : L7_es_2_recherche.json. Même recherche en SQL : script 29.
# =====================================================================
param([string]$Dossier = "C:\bdd-kit\donnees\films\groupe_09")
$ES = "http://localhost:9200"
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$r = curl.exe -s -X POST "$ES/seances/_search" -H "Content-Type: application/json" --data-binary "@$Dossier\L7_es_2_recherche.json" | ConvertFrom-Json
"Duree (took) : $($r.took) ms   Seances trouvees : $($r.hits.total.value)"
$r.hits.hits | ForEach-Object { $_._source } | Format-Table titre, cinema, debut, prix, places_libres -AutoSize | Out-String -Width 150
"Facette ville     : " + (($r.aggregations.par_ville.buckets | ForEach-Object { "$($_.key) $($_.doc_count)" }) -join " | ")
"Facette categorie : " + (($r.aggregations.par_categorie.buckets | ForEach-Object { "$($_.key) $($_.doc_count)" }) -join " | ")
