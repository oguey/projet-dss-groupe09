// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L6 · MongoDB shardé · 1/2 : préparation des collections
//
// Cluster du kit (2-mongodb-cluster) : 3 shards d'un nœud, routeur mongos.
// Données : export Oracle du script 25 (378 202 billets nettoyés, un document
// par billet avec sa séance recopiée, sans donnée personnelle).
//
// Exécution (PowerShell, depuis C:\bdd-kit) :
//   copier nosql\*.js dans C:\bdd-kit\donnees\groupe_09\ (monté en /donnees)
//   docker exec mongos mongosh --quiet /donnees/groupe_09/L6_1_preparer.js
//   puis les cinq mongoimport (voir README), puis L6_2_mesurer.js
//
// Rejouable : la base cinema09 est supprimée puis recréée.
// =====================================================================

const DB = "cinema09";
const cine = db.getSiblingDB(DB);

cine.dropDatabase();

// Taille de chunk réduite à 1 Mo (échelle du TP) : la collection fait environ
// 77 Mo ; avec la taille par défaut (128 Mo), elle tiendrait dans un seul chunk
// et le balanceur n'aurait rien à répartir.
db.getSiblingDB("config").settings.updateOne(
  { _id: "chunksize" }, { $set: { value: 1 } }, { upsert: true });

sh.enableSharding(DB);

// Les documents copiés par une migration restent sur l'ancien shard (orphelins)
// 15 minutes par défaut avant d'être supprimés : délai ramené à 0 sur chaque
// shard, pour que les mesures ne lisent pas ces copies.
for (const h of ["shard1a:27018", "shard2a:27019", "shard3a:27020"]) {
  new Mongo(h).getDB("admin").runCommand({ setParameter: 1, orphanCleanupDelaySecs: 0 });
}

// Les quatre clés comparées, une collection par clé, mêmes documents :
//   billets_site        { id_cinema: 1 }                  site seul (3 valeurs)
//   billets_spect_hash  { id_spectateur: "hashed" }       spectateur haché
//   billets_site_spect  { id_cinema: 1, id_spectateur: 1 } site puis spectateur
//   billets_date        { date_billet: 1 }                date d'achat (croissante)
// billets_brut n'est pas shardée : elle sert à mesurer la répartition des valeurs.
const cles = {
  billets_site:       { id_cinema: 1 },
  billets_spect_hash: { id_spectateur: "hashed" },
  billets_site_spect: { id_cinema: 1, id_spectateur: 1 },
  billets_date:       { date_billet: 1 },
};

for (const [coll, cle] of Object.entries(cles)) {
  cine.getCollection(coll).createIndex(cle);
  const r = sh.shardCollection(`${DB}.${coll}`, cle);
  // Index des requêtes types, identiques sur les quatre collections : seul le
  // découpage entre les shards change d'une collection à l'autre.
  cine.getCollection(coll).createIndex({ id_spectateur: 1 });
  cine.getCollection(coll).createIndex({ id_cinema: 1, date_billet: 1 });
  print(`${coll.padEnd(20)} cle ${JSON.stringify(cle).padEnd(36)} ok=${r.ok}`);
}

print("Collections pretes : lancer les cinq mongoimport, puis L6_2_mesurer.js");
