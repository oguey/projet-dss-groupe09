// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L6 · MongoDB shardé · 2/3 : mesures pour choisir la clé de sharding
//
//   docker exec mongos mongosh --quiet /donnees/groupe_09/L6_2_mesurer.js
//
// 1. répartition des valeurs dans les données (collection non shardée)
// 2. attente de la fin du travail du balanceur
// 3. répartition obtenue entre les shards, pour chaque clé
// 4. ciblage des requêtes types : combien de shards chaque requête interroge
// 5. où vont les ventes récentes (point chaud d'écriture)
// =====================================================================

const DB = "cinema09";
const cine = db.getSiblingDB(DB);
const COLLS = ["billets_site", "billets_spect_hash", "billets_site_spect", "billets_date"];
const pct = (a, b) => (100 * a / b).toFixed(1).padStart(5) + " %";

// ------------------------------------------------ 1. Répartition des valeurs
print("\n=== 1. Repartition des valeurs (billets_brut, non shardee)");
const total = cine.billets_brut.countDocuments();
print(`billets : ${total}`);
cine.billets_brut.aggregate([
  { $group: { _id: "$id_cinema", n: { $sum: 1 } } }, { $sort: { _id: 1 } }
]).forEach(d => print(`  site ${d._id} : ${String(d.n).padStart(7)}  ${pct(d.n, total)}`));

const sp = cine.billets_brut.aggregate([
  { $group: { _id: "$id_spectateur", n: { $sum: 1 } } },
  { $group: { _id: null, distincts: { $sum: 1 }, max: { $max: "$n" }, moy: { $avg: "$n" } } }
]).next();
print(`  id_spectateur : ${sp.distincts} valeurs distinctes, ${sp.moy.toFixed(1)} billets en moyenne, `
      + `${sp.max} au plus (${pct(sp.max, total)} du total)`);

const dmax = cine.billets_brut.find({}, { date_billet: 1 }).sort({ date_billet: -1 }).limit(1).next().date_billet;
const depuis = new Date(dmax.getTime() - 30 * 86400000);
const recents = cine.billets_brut.countDocuments({ date_billet: { $gt: depuis } });
print(`  date_billet : derniere vente ${dmax.toISOString().slice(0, 10)} ; `
      + `${recents} billets sur les 30 derniers jours (${pct(recents, total)})`);

// ------------------------------------------------- 2. Attente du balanceur
print("\n=== 2. Balanceur");
const debut = Date.now();
for (const c of COLLS) {
  while (true) {
    const st = db.adminCommand({ balancerCollectionStatus: `${DB}.${c}` });
    if (st.balancerCompliant) break;
    if (Date.now() - debut > 20 * 60000) { print(`  ${c} : pas equilibree apres 20 min (${st.firstComplianceViolation})`); break; }
    sleep(5000);
  }
}
print(`  equilibrage termine apres ${Math.round((Date.now() - debut) / 1000)} s`);
// Attente de la suppression des orphelins (copies laissées par les migrations)
const orphelins = () => db.getSiblingDB("admin").aggregate([{ $shardedDataDistribution: {} }]).toArray()
  .filter(d => COLLS.includes(d.ns.split(".")[1]))
  .reduce((t, d) => t + d.shards.reduce((u, s) => u + s.numOrphanedDocs, 0), 0);
while (orphelins() > 0 && Date.now() - debut < 20 * 60000) sleep(5000);
print(`  orphelins restants : ${orphelins()}`);

// ------------------------------------------- 3. Répartition entre les shards
print("\n=== 3. Documents par shard (proprietaires, hors orphelins)");
const distrib = {};
db.getSiblingDB("admin").aggregate([{ $shardedDataDistribution: {} }]).forEach(d => {
  const c = d.ns.split(".")[1];
  if (COLLS.includes(c)) distrib[c] = d.shards;
});
for (const c of COLLS) {
  const shards = distrib[c].slice().sort((a, b) => a.shardName.localeCompare(b.shardName));
  const docs = shards.map(s => s.numOwnedDocuments);
  const somme = docs.reduce((a, b) => a + b, 0);
  const uuid = cine.getCollectionInfos({ name: c })[0].info.uuid;
  const chunks = db.getSiblingDB("config").chunks.aggregate([
    { $match: { uuid: uuid } }, { $group: { _id: "$shard", n: { $sum: 1 }, jumbo: { $sum: { $cond: ["$jumbo", 1, 0] } } } }
  ]).toArray();
  const nChunks = s => (chunks.find(x => x._id === s) || { n: 0 }).n;
  const jumbo = chunks.reduce((t, x) => t + x.jumbo, 0);
  const ligne = shards.map(s => `${s.shardName} ${String(s.numOwnedDocuments).padStart(6)} (${pct(s.numOwnedDocuments, somme)}, ${nChunks(s.shardName)} chunks)`).join("  ");
  const ecart = Math.max(...docs) / Math.max(1, Math.min(...docs));
  print(`  ${c.padEnd(19)} ${ligne}  max/min = ${ecart.toFixed(2)}${jumbo ? `, ${jumbo} chunk(s) jumbo` : ""}`);
}

// ------------------------------------------------ 4. Ciblage des requêtes
// Requêtes types de la plateforme :
//   R_site     activité d'un site sur un mois (tableau de bord du site de Metz)
//   R_spect    historique d'un spectateur (espace client)
//   R_site_sp  billets d'un spectateur dans son site de rattachement
const spect = cine.billets_brut.aggregate([
  { $match: { id_cinema: 3 } }, { $group: { _id: "$id_spectateur", n: { $sum: 1 } } },
  { $sort: { n: -1 } }, { $limit: 1 }]).next()._id;
const mois = new Date(dmax.getFullYear(), dmax.getMonth(), 1);
const requetes = {
  R_site:    { id_cinema: 3, date_billet: { $gte: mois } },
  R_spect:   { id_spectateur: spect },
  R_site_sp: { id_cinema: 3, id_spectateur: spect },
};
print(`\n=== 4. Shards interroges (spectateur ${spect} ; mois a partir du ${mois.toISOString().slice(0, 10)})`);
print("  " + "collection".padEnd(19) + Object.keys(requetes).map(r => r.padStart(24)).join(""));
for (const c of COLLS) {
  let ligne = "  " + c.padEnd(19);
  for (const f of Object.values(requetes)) {
    const ex = cine.getCollection(c).find(f).explain("executionStats");
    const sh = ex.executionStats.executionStages.shards || [];
    const n = sh.length || 1;
    const examines = ex.executionStats.totalDocsExamined;
    ligne += `${n} shard(s), ${String(examines).padStart(6)} lus`.padStart(24);
  }
  print(ligne);
}

// ------------------------------------------------- 5. Point chaud d'écriture
// Les ventes des 30 derniers jours : sur quels shards seraient-elles écrites ?
print("\n=== 5. Billets des 30 derniers jours par shard (ou vont les ecritures du moment)");
for (const c of COLLS) {
  const ex = cine.getCollection(c).find({ date_billet: { $gt: depuis } }).explain("executionStats");
  const sh = ex.executionStats.executionStages.shards || [];
  const parShard = sh.map(s => `${s.shardName} ${String(s.nReturned).padStart(6)} (${pct(s.nReturned, recents)})`).join("  ");
  print(`  ${c.padEnd(19)} ${parShard}`);
}
const maxChunk = db.getSiblingDB("config").chunks.findOne(
  { uuid: cine.getCollectionInfos({ name: "billets_date" })[0].info.uuid, "max.date_billet": MaxKey });
print(`  billets_date : toute nouvelle vente (date > ${dmax.toISOString().slice(0, 10)}) va dans le chunk [.., MaxKey) du shard ${maxChunk.shard}`);
