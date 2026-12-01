# Page « indisponible » de My Semisto

Quand l'app ne répond pas, Cloudflare affichait sa page 502 par défaut. Ce
Worker la remplace par une page à la marque qui dit **si une mise à jour est
en cours** (lue dans l'API Coolify), se recharge d'elle-même dès que l'app
revient, et propose un nouvel essai au bout de 2 minutes.

- `worker.js` — le Worker, en un seul fichier (page et logo compris).
- `worker.test.mjs` — ses tests : `node --test cloudflare/page-indisponible/worker.test.mjs`
  (aussi joués par `bin/rails test`, via `test/lib/page_indisponible_worker_test.rb`).

Ce que fait le Worker, posé devant tout `my.semisto.org` :

| Ce qui arrive de l'origine | Ce que voit la personne |
|---|---|
| Une réponse de Rails (en-tête `X-Request-Id`), même une erreur | Telle quelle |
| 502/503/504 du proxy, 52x de Cloudflare, origine injoignable — pour une page HTML | La page « indisponible » (503, `Retry-After: 120`) |
| La même chose pour une requête API/JSON ou un POST | L'erreur d'origine, telle quelle |

La page interroge `/__indisponible/statut` toutes les 5 s (traité par le Worker,
jamais transmis à Rails) : `{ application: "ok" | "indisponible", deploiement: {…} }`.

Quatre états : **mise à jour en cours** (depuis quand, durée habituelle, titre
du commit), **redémarrage** (un déploiement vient de finir), **panne** (aucun
déploiement en cours) et, si Coolify ne répond pas ou que le jeton manque,
**« c'est peut-être une mise à jour, réessaie dans 2 minutes »**.

## Mise en place (Michael)

### 1. Coolify — supprimer le 502 pendant les mises à jour

Avec une sonde de santé, Coolify garde l'ancien conteneur en service tant que
le nouveau n'a pas fini de démarrer (migrations comprises) : plus de coupure
pendant un déploiement normal.

1. Application `terranova` → onglet **Healthcheck** → activer.
2. Path `/up` · Port `3000` · Scheme `http` · Return code `200` ·
   Interval `5` · Timeout `5` · Retries `10` · Start period `60`.
3. Onglet **General** : le champ **Ports Mappings** doit être vide (sinon
   Coolify ne fait pas de bascule progressive).
4. Enregistrer, puis **Redeploy**.

### 2. Coolify — un jeton en lecture seule pour le Worker

**Keys & Tokens → API tokens** → nom `page-indisponible`, permission
**read** seulement → copier le jeton.

### 3. Cloudflare — le Worker

1. **Workers & Pages → Create → Start with Hello World**, nom
   `my-semisto-indisponible` → **Deploy**.
2. **Edit code** → remplacer tout par le contenu de `worker.js` → **Deploy**.
3. **Settings → Variables and Secrets → Add** : type **Secret**, nom
   `COOLIFY_TOKEN`, valeur = le jeton de l'étape 2, puis deux variables en clair : `COOLIFY_API` (l'adresse de l'API, ex. `https://coolify.exemple.org/api/v1`) et `COOLIFY_APPLICATION` (l'identifiant de l'app dans Coolify) → **Deploy**.
4. **Settings → Domains & Routes → Add → Route** : `my.semisto.org/*`, zone
   `semisto.org`, **Failure mode : Fail open (proceed)**. Refaire pour
   `app.semisto.org/*`.

### 4. Vérifier

Ouvrir `https://my.semisto.org/__indisponible/statut` : on doit lire
`"application":"ok"` et `"connu":true`. `"connu":false` = jeton absent ou refusé.

## Bon à savoir

- Plan gratuit : 100 000 requêtes Worker par jour. Au-delà, « Fail open »
  laisse passer le trafic sans Worker (on retrouve juste la page Cloudflare).
- La réponse de Coolify est gardée 10 s en cache par le Worker.
- Mettre à jour la page = recoller `worker.js` dans l'éditeur Cloudflare.
