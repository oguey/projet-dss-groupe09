// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L6 · MongoDB shardé · 3/3 : sharding par zones (ADR-02)
//
//   docker exec mongos mongosh --quiet /donnees/groupe_09/L6_3_zones.js
//
// Contrainte retenue par le groupe : les données personnelles d'un spectateur
// ne quittent jamais son site de rattachement. billets_zone (préparée par
// L6_1_preparer.js) a pour clé { site_rattachement: 1, id_spectateur: 1 } et
// une zone par site, épinglée sur un shard.
// Comparaison avec billets_spect_hash, la meilleure clé sans contrainte (L6_2).
//
// 1. respect de la contrainte : documents de chaque site par shard
// 2. répartition entre les shards (le prix de la contrainte)
// 3. ciblage des requêtes types
// 4. où vont les ventes récentes
// =====================================================================

const DB = "cinema09";
const cine = db.getSiblingDB(DB);
const pct = (a, b) => (100 * a / b).toFixed(1).padStart(5) + " %";
const ZONE_DE = { 2: "shard1-rs", 3: "shard2-rs", 4: "shard3-rs" };   // site -> shard
const NOM = { 2: "Nancy", 3: "Metz", 4: "Reims" };

// Attente de la conformité du balanceur et de la suppression des orphelins
const debut = Date.now();
while (!db.adminCommand({ balancerCollectionStatus: `${DB}.billets_zone` }).balancerCompliant
       && Date.now() - debut < 20 * 60000) sleep(5000);
const orphelins = () => db.getSiblingDB("admin").aggregate([{ $shardedDataDistribution: {} }]).toArray()
  .filter(d => d.ns === `${DB}.billets_zone`)
  .reduce((t, d) => t + d.shards.reduce((u, s) => u + s.numOrphanedDocs, 0), 0);
while (orphelins() > 0 && Date.now() - debut < 20 * 60000) sleep(5000);
print(`Balanceur conforme apres ${Math.round((Date.now() - debut) / 1000)} s ; orphelins : ${orphelins()}`);

// ------------------------------------------- 1. Respect de la contrainte
// Lecture directe de chaque shard (connexion au nœud, hors routeur) : on compte
// ce qui y est physiquement stocké, site de rattachement par site.
print("\n=== 1. Billets stockes sur chaque shard, par site de rattachement du spectateur");
const NOEUDS = { "shard1-rs": "shard1a:27018", "shard2-rs": "shard2a:27019", "shard3-rs": "shard3a:27020" };
let horsZone = 0;
const total = cine.billets_zone.countDocuments();
const parShard = {};
for (const [shard, hote] of Object.entries(NOEUDS)) {
  const coll = new Mongo(hote).getDB(DB).billets_zone;
  const lignes = coll.aggregate([{ $group: { _id: "$site_rattachement", n: { $sum: 1 } } }, { $sort: { _id: 1 } }]).toArray();
  parShard[shard] = lignes.reduce((t, l) => t + l.n, 0);
  for (const l of lignes) if (ZONE_DE[l._id] !== shard) horsZone += l.n;
  print(`  ${shard} : ` + (lignes.map(l => `${NOM[l._id]} ${l.n}`).join(", ") || "vide"));
}
print(`  billets hors du shard de leur site de rattachement : ${horsZone} (attendu 0)`);

// Billets achetés dans un autre cinéma que celui de rattachement : stockés dans
// la zone du spectateur, pas dans celle de la séance.
const ailleurs = cine.billets_zone.countDocuments({ $expr: { $ne: ["$id_cinema", "$site_rattachement"] } });
print(`  billets pris dans un autre site que le site de rattachement : ${ailleurs} (${pct(ailleurs, total)}), ranges dans la zone du spectateur`);

// --------------------------------------------- 2. Répartition (le prix)
print("\n=== 2. Repartition entre les shards");
const docs = Object.values(parShard);
print("  billets_zone        " + Object.entries(parShard).map(([s, n]) => `${s} ${n} (${pct(n, total)})`).join("  ")
      + `  max/min = ${(Math.max(...docs) / Math.min(...docs)).toFixed(2)}`);
const hash = db.getSiblingDB("admin").aggregate([{ $shardedDataDistribution: {} }]).toArray()
  .find(d => d.ns === `${DB}.billets_spect_hash`);
if (hash) {
  const h = hash.shards.slice().sort((a, b) => a.shardName.localeCompare(b.shardName));
  const hd = h.map(s => s.numOwnedDocuments);
  print("  billets_spect_hash  " + h.map(s => `${s.shardName} ${s.numOwnedDocuments} (${pct(s.numOwnedDocuments, total)})`).join("  ")
        + `  max/min = ${(Math.max(...hd) / Math.min(...hd)).toFixed(2)}`);
}

// --------------------------------------------------- 3. Ciblage
const dmax = cine.billets_zone.find({}, { date_billet: 1 }).sort({ date_billet: -1 }).limit(1).next().date_billet;
const mois = new Date(dmax.getFullYear(), dmax.getMonth(), 1);
const depuis = new Date(dmax.getTime() - 30 * 86400000);
const spect = 1195;   // même spectateur que dans L6_2_mesurer.js
const siteSp = cine.billets_zone.findOne({ id_spectateur: spect }).site_rattachement;
const requetes = {
  "historique, site connu":   { site_rattachement: siteSp, id_spectateur: spect },
  "historique, site inconnu": { id_spectateur: spect },
  "seances de Metz, mois":    { id_cinema: 3, date_billet: { $gte: mois } },
};
print(`\n=== 3. Shards interroges (spectateur ${spect}, rattache a ${NOM[siteSp]} ; mois a partir du ${mois.toISOString().slice(0, 10)})`);
for (const [nom, f] of Object.entries(requetes)) {
  let ligne = "  " + nom.padEnd(27);
  for (const c of ["billets_zone", "billets_spect_hash"]) {
    const ex = cine.getCollection(c).find(f).explain("executionStats");
    const n = (ex.executionStats.executionStages.shards || []).length || 1;
    ligne += `${c}: ${n} shard(s), ${String(ex.executionStats.totalDocsExamined).padStart(6)} lus   `;
  }
  print(ligne);
}

// ------------------------------------------------ 4. Ventes récentes
print("\n=== 4. Billets des 30 derniers jours par shard");
const recents = cine.billets_zone.countDocuments({ date_billet: { $gt: depuis } });
for (const c of ["billets_zone", "billets_spect_hash"]) {
  const sh = cine.getCollection(c).find({ date_billet: { $gt: depuis } }).explain("executionStats").executionStats.executionStages.shards || [];
  print(`  ${c.padEnd(19)} ` + sh.slice().sort((a, b) => a.shardName.localeCompare(b.shardName))
        .map(s => `${s.shardName} ${String(s.nReturned).padStart(5)} (${pct(s.nReturned, recents)})`).join("  "));
}
