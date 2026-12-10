// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L6 · MongoDB shardé · 1/3 : préparation des collections
//
// Cluster du kit (2-mongodb-cluster) : 3 shards d'un nœud, routeur mongos.
// Données : export Oracle du script 25 (378 202 billets nettoyés, un document
// par billet avec sa séance recopiée, sans donnée personnelle).
//
// Exécution (PowerShell, depuis C:\bdd-kit) :
//   copier nosql\*.js dans C:\bdd-kit\donnees\groupe_09\ (monté en /donnees)
//   docker exec mongos mongosh --quiet /donnees/groupe_09/L6_1_preparer.js
//   puis les six mongoimport (voir README), puis L6_2_mesurer.js et L6_3_zones.js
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

// ---------------------------------------------------------------------------
// ADR-02 : contrainte retenue par le groupe, « les données personnelles d'un
// spectateur ne quittent jamais son site de rattachement ». Une zone par site,
// chacune épinglée sur un shard ; clé préfixée par le site de rattachement.
// Les plages de zones sont posées avant shardCollection : les chunks initiaux
// sont créés directement sur le shard de leur zone, rien n'est migré ensuite.
// ---------------------------------------------------------------------------
const ZONES = [
  { site: 2, zone: "NANCY", shard: "shard1-rs" },
  { site: 3, zone: "METZ",  shard: "shard2-rs" },
  { site: 4, zone: "REIMS", shard: "shard3-rs" },
];
const NS_ZONE = `${DB}.billets_zone`;
for (const z of ZONES) {
  const bornes = [{ site_rattachement: z.site, id_spectateur: MinKey },
                  { site_rattachement: z.site + 1, id_spectateur: MinKey }];
  db.adminCommand({ updateZoneKeyRange: NS_ZONE, min: bornes[0], max: bornes[1], zone: null });
  sh.addShardToZone(z.shard, z.zone);
  sh.updateZoneKeyRange(NS_ZONE, bornes[0], bornes[1], z.zone);
}
const cleZone = { site_rattachement: 1, id_spectateur: 1 };
cine.billets_zone.createIndex(cleZone);
const rz = sh.shardCollection(NS_ZONE, cleZone);
cine.billets_zone.createIndex({ id_spectateur: 1 });
cine.billets_zone.createIndex({ id_cinema: 1, date_billet: 1 });
print(`${"billets_zone".padEnd(20)} cle ${JSON.stringify(cleZone).padEnd(36)} ok=${rz.ok}, zones ${ZONES.map(z => z.zone + "->" + z.shard).join(", ")}`);

print("Collections pretes : lancer les six mongoimport, puis L6_2_mesurer.js et L6_3_zones.js");
