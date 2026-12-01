// My Semisto — page « indisponible » servie par un Worker Cloudflare.
//
// Le Worker est posé devant TOUT my.semisto.org. Quand l'app répond, il rend
// sa réponse telle quelle. Quand elle ne répond pas (502/503/504 du proxy
// Coolify, 52x de Cloudflare, ou origine injoignable), il sert à la place une
// page à la marque qui dit si une mise à jour est en cours (API Coolify, en
// lecture seule) et qui se recharge d'elle-même dès que l'app revient.
//
// Un seul fichier, à coller tel quel dans l'éditeur du dashboard Cloudflare.
// Mise en place : cloudflare/page-indisponible/README.md. Tests :
// `node --test cloudflare/page-indisponible/` (aussi joués par bin/rails test).

// L'adresse de l'API Coolify et l'identifiant de l'app viennent des variables
// du Worker (COOLIFY_API, COOLIFY_APPLICATION), comme le jeton : rien de
// l'infrastructure n'est écrit dans ce dépôt public.
export const CHEMIN_STATUT = "/__indisponible/statut";

// Une réponse de Rails porte toujours X-Request-Id : un 503 de Rails (rare)
// reste celui de Rails. Seules les erreurs du proxy ou de Cloudflare sont
// remplacées.
const CODES_PANNE = new Set([502, 503, 504, 520, 521, 522, 523, 524, 525, 526, 527, 530]);
const EN_COURS = new Set(["in_progress", "queued"]);
const CACHE_SECONDES = 10;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname === CHEMIN_STATUT) return statut(request, env, ctx);

    let reponse = null;
    try {
      reponse = await fetch(request);
    } catch (_) {
      reponse = null;
    }
    if (reponse && !estPanne(reponse)) return reponse;

    if (!veutUnePage(request)) {
      return reponse || new Response("My Semisto est momentanément indisponible.", {
        status: 503,
        headers: { "content-type": "text/plain; charset=utf-8", "retry-after": "120" },
      });
    }

    const deploiement = await etatDeploiement(env, ctx);
    return new Response(page(deploiement), {
      status: 503,
      headers: {
        "content-type": "text/html; charset=utf-8",
        "cache-control": "no-store",
        "retry-after": "120",
      },
    });
  },
};

export function estPanne(reponse) {
  return CODES_PANNE.has(reponse.status) && !reponse.headers.has("x-request-id");
}

function veutUnePage(request) {
  if (request.method !== "GET" && request.method !== "HEAD") return false;
  return (request.headers.get("accept") || "").includes("text/html");
}

// Ce que la page interroge toutes les 5 s : l'app répond-elle, et un
// déploiement est-il en cours ?
async function statut(request, env, ctx) {
  let application = "indisponible";
  try {
    const up = await fetch(new URL("/up", request.url), {
      headers: { accept: "text/html" },
      signal: AbortSignal.timeout(4000),
    });
    if (up.ok) application = "ok";
  } catch (_) {}

  const deploiement = await etatDeploiement(env, ctx);
  return Response.json({ application, deploiement }, { headers: { "cache-control": "no-store" } });
}

// { connu: false } quand on ne peut pas savoir (pas de jeton, Coolify muet).
export async function etatDeploiement(env, ctx) {
  if (!env || !env.COOLIFY_TOKEN || !env.COOLIFY_API || !env.COOLIFY_APPLICATION) return { connu: false };
  const COOLIFY_API = env.COOLIFY_API.replace(/\/$/, "");
  const APPLICATION = env.COOLIFY_APPLICATION;

  const cle = new Request(`https://cache.interne/coolify/${APPLICATION}`);
  const cache = typeof caches !== "undefined" ? caches.default : null;
  if (cache) {
    const enCache = await cache.match(cle);
    if (enCache) return enCache.json();
  }

  let etat;
  try {
    const r = await fetch(`${COOLIFY_API}/deployments/applications/${APPLICATION}?take=10`, {
      headers: { authorization: `Bearer ${env.COOLIFY_TOKEN}`, accept: "application/json" },
      signal: AbortSignal.timeout(3000),
    });
    etat = r.ok ? resumer(await r.json(), Date.now()) : { connu: false };
  } catch (_) {
    etat = { connu: false };
  }

  if (cache && etat.connu) {
    const aGarder = Response.json(etat, { headers: { "cache-control": `max-age=${CACHE_SECONDES}` } });
    const ecrire = cache.put(cle, aGarder);
    if (ctx && ctx.waitUntil) ctx.waitUntil(ecrire);
  }
  return etat;
}

// Résume l'historique Coolify : le déploiement en cours s'il y en a un, la
// durée habituelle (médiane des derniers réussis) et la fin du dernier.
export function resumer(json, maintenant) {
  const liste = Array.isArray(json) ? json : (json && json.deployments) || [];
  const enCours = liste.find((d) => EN_COURS.has(d.status));
  const finis = liste.filter((d) => d.status === "finished" && d.created_at && d.updated_at);
  const durees = finis
    .map((d) => (Date.parse(d.updated_at) - Date.parse(d.created_at)) / 1000)
    .filter((s) => s > 0)
    .sort((a, b) => a - b);
  const mediane = durees.length ? durees[Math.floor(durees.length / 2)] : null;
  const dernierFini = finis
    .map((d) => Date.parse(d.updated_at))
    .sort((a, b) => b - a)[0];

  return {
    connu: true,
    en_cours: Boolean(enCours),
    depuis_s: enCours && enCours.created_at ? Math.max(0, Math.round((maintenant - Date.parse(enCours.created_at)) / 1000)) : null,
    titre: enCours ? titreDuCommit(enCours.commit_message) : null,
    duree_habituelle_s: mediane ? Math.round(mediane) : null,
    fini_il_y_a_s: dernierFini ? Math.round((maintenant - dernierFini) / 1000) : null,
  };
}

function titreDuCommit(message) {
  if (!message) return null;
  const ligne = String(message).split("\n")[0].replace(/\s*\(#\d+\)\s*$/, "").trim();
  return ligne ? ligne.slice(0, 160) : null;
}

function echapper(texte) {
  return String(texte).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

// Le logo My Semisto (public/my-semisto.svg), en ligne : l'app est justement
// injoignable quand cette page s'affiche.
const LOGO = `<rect width="1024" height="1024" rx="230" fill="#f7f3ea"/><path d="M512,455 C660,490 627,239 511,186 C391,245 361,490 512,455 Z" fill="#6d7a00" fill-opacity="0.38"/><path d="M512,454 C645,487 638,241 515,179 C402,237 376,483 512,454 Z" fill="#6d7a00" fill-opacity="0.38"/><path d="M511,456 C649,482 624,243 506,180 C391,246 373,491 511,456 Z" fill="#6d7a00" fill-opacity="0.38"/><path d="M560,485 C600,620 802,489 799,348 C675,269 467,378 560,485 Z" fill="#b01a19" fill-opacity="0.38"/><path d="M561,483 C606,612 810,482 799,345 C682,280 465,368 561,483 Z" fill="#b01a19" fill-opacity="0.38"/><path d="M565,481 C622,623 806,476 801,341 C682,274 474,373 565,481 Z" fill="#b01a19" fill-opacity="0.38"/><path d="M559,539 C465,643 689,748 800,680 C800,545 598,404 559,539 Z" fill="#ef9b0d" fill-opacity="0.38"/><path d="M565,541 C477,651 698,750 804,673 C802,544 611,398 565,541 Z" fill="#ef9b0d" fill-opacity="0.38"/><path d="M561,541 C472,647 675,755 797,682 C796,555 616,412 561,541 Z" fill="#ef9b0d" fill-opacity="0.38"/><path d="M512,567 C376,543 388,777 511,837 C633,782 665,547 512,567 Z" fill="#234766" fill-opacity="0.38"/><path d="M511,572 C377,537 395,786 509,847 C636,790 663,551 511,572 Z" fill="#234766" fill-opacity="0.38"/><path d="M513,567 C375,541 390,783 519,841 C630,779 647,529 513,567 Z" fill="#234766" fill-opacity="0.38"/><path d="M460,542 C410,410 217,548 225,681 C342,745 553,641 460,542 Z" fill="#5b5781" fill-opacity="0.38"/><path d="M460,543 C409,416 213,547 226,682 C337,758 567,657 460,543 Z" fill="#5b5781" fill-opacity="0.38"/><path d="M464,540 C416,401 227,533 230,673 C340,741 560,638 464,540 Z" fill="#5b5781" fill-opacity="0.38"/><path d="M463,485 C555,362 341,278 228,353 C224,483 421,619 463,485 Z" fill="#2d6a4f" fill-opacity="0.38"/><path d="M463,485 C562,366 338,287 224,350 C211,486 425,617 463,485 Z" fill="#2d6a4f" fill-opacity="0.38"/><path d="M464,484 C565,370 337,268 232,348 C221,470 415,609 464,484 Z" fill="#2d6a4f" fill-opacity="0.38"/><path d="M512,454 C650,478 630,243 512,182 C394,245 366,478 512,454 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M512,201 L512,427" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M512,340 L564,304" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M512,302 L460,266" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M562,483 C610,616 805,482 798,347 C687,274 469,377 562,483 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M781,357 L586,469" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M661,426 L718,453" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M694,407 L699,344" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M562,541 C466,645 686,747 798,677 C804,548 611,400 562,541 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M781,667 L586,555" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M661,598 L666,661" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M694,617 L751,590" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M512,570 C369,546 394,782 512,842 C633,785 654,544 512,570 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M512,823 L512,597" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M512,684 L460,720" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M512,722 L564,758" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M462,541 C411,400 215,545 226,677 C340,749 557,648 462,541 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M243,667 L438,555" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M363,598 L306,571" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M330,617 L325,680" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M462,483 C552,375 337,277 226,347 C218,479 417,618 462,483 Z" fill="none" stroke="#4a4668" stroke-width="11" stroke-linejoin="round"/><path d="M243,357 L438,469" stroke="#4a4668" stroke-width="8" stroke-linecap="round" fill="none"/><path d="M363,426 L358,363" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M330,407 L273,434" stroke="#4a4668" stroke-opacity="0.75" stroke-width="5" stroke-linecap="round" fill="none"/><circle cx="512" cy="512" r="38" fill="#f7f3ea"/><circle cx="512" cy="512" r="24" fill="#2b2940"/>`;

// Les textes de la page selon l'état. Écrite sans dépendance : elle sert au
// rendu côté Worker ET est recopiée telle quelle dans la page (toString), qui
// la rejoue à chaque relevé — une seule source pour les deux.
export function textes(etat) {
  function duree(s) {
    if (s == null) return null;
    if (s < 60) return "moins d'une minute";
    const m = Math.round(s / 60);
    return m === 1 ? "1 minute" : m + " minutes";
  }
  if (etat && etat.connu && etat.en_cours) {
    const depuis = duree(etat.depuis_s);
    const habituelle = duree(etat.duree_habituelle_s);
    let corps = "Une nouvelle version est en train d'être installée";
    corps += depuis ? ", depuis " + depuis + "." : ".";
    if (habituelle) corps += " Ça prend d'habitude environ " + habituelle + ".";
    corps += " Tu n'as rien à faire : la page se rechargera d'elle-même.";
    let progression = null;
    if (etat.depuis_s != null && etat.duree_habituelle_s) {
      progression = Math.min(0.95, Math.max(0.03, etat.depuis_s / etat.duree_habituelle_s));
    }
    return { ton: "maj", badge: "Mise à jour en cours", titre: "My Semisto se met à jour", corps, programme: etat.titre || null, progression };
  }
  if (etat && etat.connu && etat.fini_il_y_a_s != null && etat.fini_il_y_a_s < 300) {
    return {
      ton: "maj",
      badge: "Redémarrage",
      titre: "My Semisto redémarre",
      corps: "Une mise à jour vient de se terminer, il y a " + duree(etat.fini_il_y_a_s) + ". L'application redémarre : encore quelques instants, la page se rechargera d'elle-même.",
      programme: null,
      progression: null,
    };
  }
  if (etat && etat.connu) {
    return {
      ton: "panne",
      badge: "Panne",
      titre: "My Semisto ne répond pas",
      corps: "Ce n'est pas une mise à jour : aucun déploiement n'est en cours. Réessaie dans 2 minutes ; si ça dure, préviens l'équipe.",
      programme: null,
      progression: null,
    };
  }
  return {
    ton: "inconnu",
    badge: "Indisponible",
    titre: "My Semisto revient dans un instant",
    corps: "C'est peut-être une mise à jour en cours. Réessaie dans 2 minutes : la page se rechargera d'elle-même dès que My Semisto répond.",
    programme: null,
    progression: null,
  };
}

export function page(etat) {
  const t = textes(etat);
  return `<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>My Semisto — ${echapper(t.badge.toLowerCase())}</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Lato:wght@400;700;900&display=swap">
<style>
:root {
  --fond: #f7f3ea; --carte: #fffdf8; --encre: #2b2940; --doux: #6e6355; --trait: #e6dfd2;
  --prune: #5b5781; --prune-pale: #e8e6f0; --foret: #2d6a4f; --foret-pale: #dcebe3;
  --rouge: #b01a19; --rouge-pale: #f6e1e0;
}
@media (prefers-color-scheme: dark) {
  :root {
    --fond: #1a1829; --carte: #232136; --encre: #f1eee8; --doux: #b4acce; --trait: #34314d;
    --prune: #b4acce; --prune-pale: #2f2c47; --foret: #8cc9a8; --foret-pale: #1f3a2e;
    --rouge: #f0908f; --rouge-pale: #3d2224;
  }
}
* { box-sizing: border-box; margin: 0; }
body {
  min-height: 100dvh; display: grid; place-items: center; padding: 24px 16px;
  background: var(--fond); color: var(--encre);
  font: 16px/1.55 "Lato", ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
  -webkit-font-smoothing: antialiased;
}
main { width: min(100%, 520px); text-align: center; }
.logo { width: 88px; height: 88px; margin: 0 auto 20px; display: block; }
.logo.vit { animation: respire 3.2s ease-in-out infinite; }
@keyframes respire { 50% { transform: scale(1.05) rotate(4deg); } }
@media (prefers-reduced-motion: reduce) { .logo.vit { animation: none; } }
.marque { font-weight: 900; letter-spacing: -0.01em; color: var(--prune); font-size: 15px; margin-bottom: 28px; }
.carte { background: var(--carte); border: 1px solid var(--trait); border-radius: 18px; padding: 28px 28px 24px; box-shadow: 0 1px 2px rgba(43,41,64,.05), 0 12px 32px -12px rgba(43,41,64,.18); }
.badge { display: inline-flex; align-items: center; gap: 8px; font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: .08em; padding: 5px 12px; border-radius: 999px; background: var(--prune-pale); color: var(--prune); }
.badge::before { content: ""; width: 8px; height: 8px; border-radius: 50%; background: currentColor; }
[data-ton="maj"] .badge { background: var(--foret-pale); color: var(--foret); }
[data-ton="maj"] .badge::before { animation: pouls 1.4s ease-in-out infinite; }
[data-ton="panne"] .badge { background: var(--rouge-pale); color: var(--rouge); }
@keyframes pouls { 50% { opacity: .25; } }
h1 { font-size: 26px; line-height: 1.2; font-weight: 900; letter-spacing: -0.02em; margin: 16px 0 10px; }
.corps { color: var(--doux); }
.programme { margin-top: 16px; padding: 10px 14px; border-radius: 10px; background: var(--fond); font-size: 14px; text-align: left; }
.programme b { display: block; font-size: 11px; text-transform: uppercase; letter-spacing: .08em; color: var(--doux); margin-bottom: 2px; }
.barre { margin-top: 18px; height: 6px; border-radius: 999px; background: var(--trait); overflow: hidden; }
.barre span { display: block; height: 100%; background: var(--foret); border-radius: inherit; transition: width 1s ease; }
.pied { margin-top: 22px; padding-top: 18px; border-top: 1px solid var(--trait); display: flex; flex-wrap: wrap; gap: 12px; align-items: center; justify-content: space-between; font-size: 14px; color: var(--doux); text-align: left; }
button { font: inherit; font-weight: 700; color: #fff; background: var(--prune); border: 0; border-radius: 10px; padding: 9px 16px; cursor: pointer; }
@media (prefers-color-scheme: dark) { button { color: #1a1829; } }
button:focus-visible { outline: 2px solid var(--prune); outline-offset: 2px; }
[hidden] { display: none !important; }
</style>
</head>
<body>
<main data-ton="${t.ton}" id="etat">
  <svg class="logo vit" viewBox="0 0 1024 1024" aria-hidden="true">${LOGO}</svg>
  <p class="marque">My Semisto</p>
  <section class="carte" aria-live="polite">
    <span class="badge" id="badge">${echapper(t.badge)}</span>
    <h1 id="titre">${echapper(t.titre)}</h1>
    <p class="corps" id="corps">${echapper(t.corps)}</p>
    <p class="programme" id="programme"${t.programme ? "" : " hidden"}><b>Au programme</b><span id="programme-texte">${echapper(t.programme || "")}</span></p>
    <div class="barre" id="barre"${t.progression == null ? " hidden" : ""}><span id="barre-remplie" style="width:${Math.round((t.progression || 0) * 100)}%"></span></div>
    <div class="pied">
      <span id="decompte">Vérification toutes les 5 s</span>
      <button type="button" id="reessayer">Réessayer maintenant</button>
    </div>
  </section>
</main>
<script>
(function () {
  var textes = ${textes.toString()};
  var DELAI = 120, reste = DELAI;
  function $(id) { return document.getElementById(id); }
  function afficher(etat) {
    var t = textes(etat);
    $("etat").setAttribute("data-ton", t.ton);
    $("badge").textContent = t.badge;
    $("titre").textContent = t.titre;
    $("corps").textContent = t.corps;
    $("programme").hidden = !t.programme;
    $("programme-texte").textContent = t.programme || "";
    $("barre").hidden = t.progression == null;
    if (t.progression != null) $("barre-remplie").style.width = Math.round(t.progression * 100) + "%";
    document.title = "My Semisto — " + t.badge.toLowerCase();
  }
  function relever() {
    fetch("${CHEMIN_STATUT}", { cache: "no-store" })
      .then(function (r) { return r.json(); })
      .then(function (s) {
        if (s.application === "ok") return location.reload();
        afficher(s.deploiement);
      })
      .catch(function () {});
  }
  function battre() {
    reste -= 1;
    if (reste <= 0) return location.reload();
    var m = Math.floor(reste / 60), s = reste % 60;
    $("decompte").textContent = "Nouvel essai dans " + m + ":" + (s < 10 ? "0" : "") + s + " · vérification toutes les 5 s";
  }
  $("reessayer").addEventListener("click", function () { location.reload(); });
  setInterval(battre, 1000);
  setInterval(relever, 5000);
})();
</script>
</body>
</html>`;
}
