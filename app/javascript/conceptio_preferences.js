// #1192 — LES PRÉFÉRENCES DE CALQUES DE L'ÉDITEUR CONCEPTION, CÔTÉ CLIENT.
//
// UNE SEULE MÉCANIQUE POUR LES TROIS FAMILLES (WASPA, WalOnMap, croquis), parce
// que trois chemins parallèles vieilliraient de trois façons. Les deux
// contrôleurs Stimulus de l'éditeur (`data-layers` et `concept-canvas`) passent
// par ce magasin ; le serveur fait foi (`ConceptioLayerPreferences`), le
// localStorage n'en est plus qu'un MIROIR pour le terrain sans réseau.
//
// ── CE QUI EST GROUPÉ, ET POURQUOI (ISC-1217) ───────────────────────────────
//
// Un glissement de curseur d'opacité émet un `input` par pixel parcouru : une
// écriture par événement, ce sont des dizaines de requêtes pour un seul geste.
// Les deltas s'accumulent donc dans `pending` et partent une fois, après
// `DELAI` de silence — le geste posé. L'écran, lui, ne attend rien : il est
// peint immédiatement par l'appelant, l'aller-retour serveur ne fait que ranger.
//
// ── HORS LIGNE (ISC-1216) ───────────────────────────────────────────────────
//
// Le comportement retenu est **rejouer à la reconnexion, sans jamais toucher la
// file de synchro du mode terrain**. Un échec réseau laisse `pending` en place
// (donc rien n'est perdu) et réarme l'envoi ; l'événement `online` le déclenche
// aussi. Le geste reste effectif sur l'appareil par le miroir localStorage, et
// la file de synchro des CROQUIS — celle qui porte des traits, c'est-à-dire de
// la donnée de conception — n'est pas polluée par un réglage de vue : un œil
// fermé n'est pas un trait, il n'a rien à faire dans la file qui les rejoue.
//
// ── QUITTER LA PAGE PENDANT LE SILENCE (#1224) ──────────────────────────────
//
// Grouper l'écriture ouvre une fenêtre de `DELAI` pendant laquelle le geste
// n'est QUE dans `pending`. Or l'éditeur navigue : poser un élément de faune,
// changer l'équidistance, suivre un lien — chacun fait un aller-retour serveur
// complet. Un œil fermé puis une navigation dans la foulée, et la minuterie
// mourait avec la page : le geste était perdu, exactement le défaut que #1192
// prétendait clore. `pagehide` vide donc la file avant le départ, et l'envoi se
// fait en `keepalive` — le seul mode où le navigateur s'engage à terminer une
// requête dont la page n'existera plus (fetch spec, § « keepalive flag »).
//
// ── LE RANGEMENT SE DIT (#1224) ─────────────────────────────────────────────
//
// Une écriture différée est invisible du dehors : rien, dans le DOM, ne dit si
// elle est partie. Un banc qui recharge pour vérifier la persistance ne pouvait
// donc que PARIER sur une durée. `conceptioRangement` publie l'état réel de la
// page — combien d'écritures le serveur a acquittées, et s'il reste quelque
// chose à ranger — pour que l'attente porte sur un FAIT et non sur une horloge.
// Le compteur est celui de la PAGE, pas d'une instance : l'éditeur monte trois
// magasins (le groupe SVG, le panneau de calques, le canvas) et personne, au
// dehors, n'a à savoir lequel des trois a rangé le geste.
//
// ── LA FILE QUI SURVIT À LA PAGE (#1227) ────────────────────────────────────
//
// `keepalive` est une PROMESSE du navigateur, pas un accusé de réception, et
// mesurée sur ce dépôt elle en perd quatre sur dix : 10 départs au `pagehide`,
// 6 `PATCH` arrivés (relevé de la PR #1227, base ET `log/test.log` d'accord).
// `navigator.sendBeacon` ne l'aurait pas fermé — dans Chromium il passe par le
// MÊME `KeepAliveURLLoader` que `fetch(..., keepalive)`, c'est la même plomberie
// sous un autre nom, et il n'aurait rien dit non plus d'un onglet tué ou d'un
// réseau coupé.
//
// Ce qui rend la livraison certaine, c'est de ne plus dépendre du départ : tout
// geste est POSÉ dans une file persistante (`localStorage`) **au moment où il
// est fait**, et il n'en SORT que sur un acquittement du serveur. Au moment où
// il est fait, et non au moment de l'envoi : sinon un onglet tué pendant le
// silence de 400 ms n'aurait rien laissé derrière lui, et c'est précisément
// l'une des morts que cette file est censée couvrir. Ce qui n'est pas arrivé
// est donc encore là au chargement suivant, et repart. Le vidage au `pagehide`
// reste — c'est le chemin RAPIDE, celui qui range dans la seconde quand il
// marche ; la file est la garantie.
//
// ── CE QU'UNE FILE REJOUÉE N'A PAS LE DROIT DE FAIRE ────────────────────────
//
// Ressusciter un réglage que la personne a changé entre-temps depuis un autre
// onglet ou une autre machine. D'où la règle, qui tient en une ligne : **une
// entrée rejouée n'écrit une feuille que là où le serveur tient ENCORE la
// valeur sur laquelle le geste a été posé** ; partout ailleurs, c'est le serveur
// qui gagne et la feuille est abandonnée. Chaque entrée emporte donc son `avant`
// — la valeur servie au moment du geste, feuille par feuille, avec la
// distinction « le serveur n'avait rien » / « le serveur avait ceci » — et le
// rejeu la compare à l'état que le serveur vient de rendre. C'est un trois-voies
// classique, arbitré côté client, sans horloge : deux machines n'ont pas la même
// heure, elles ont la même vue du serveur.
const DELAI = 400
// Une entrée qui traîne depuis plus d'une semaine ne dit plus rien de ce que la
// personne veut voir : on la jette plutôt que de la rejouer.
const AGE_MAX_FILE = 7 * 24 * 60 * 60 * 1000
// Borne de sûreté : un `localStorage` n'est pas un journal.
const MAX_ENTREES = 50

const magasins = new Set()

export const rangement = {
  // Écritures ACQUITTÉES par le serveur depuis le chargement de la page.
  rangees: 0,
  // Reste-t-il quelque chose à ranger, où que ce soit sur la page ? (delta
  // accumulé, minuterie armée, ou requête encore en vol)
  enAttente: () => [ ...magasins ].some((magasin) => magasin.enAttente())
}

if (typeof window !== "undefined") window.conceptioRangement = rangement

function fusionner(cible, delta) {
  Object.entries(delta || {}).forEach(([cle, valeur]) => {
    if (valeur && typeof valeur === "object" && !Array.isArray(valeur)) {
      cible[cle] = fusionner(cible[cle] && typeof cible[cle] === "object" ? cible[cle] : {}, valeur)
    } else {
      cible[cle] = valeur
    }
  })
  return cible
}

// Les FEUILLES d'un delta, chacune avec son chemin : `waspa/plants/hidden`,
// `geo/ortho/v`. C'est la maille à laquelle le rejeu arbitre — un geste sur
// l'œil des plantes n'a pas à être abandonné parce qu'un autre onglet a bougé
// l'opacité de l'ortho.
function feuilles(objet, chemin = [], sortie = []) {
  Object.entries(objet || {}).forEach(([cle, valeur]) => {
    if (valeur && typeof valeur === "object" && !Array.isArray(valeur)) feuilles(valeur, [ ...chemin, cle ], sortie)
    else sortie.push([ [ ...chemin, cle ], valeur ])
  })
  return sortie
}

function nouvelId() {
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`
}

function poserFeuille(cible, chemin, valeur) {
  const dernier = chemin[chemin.length - 1]
  let noeud = cible
  chemin.slice(0, -1).forEach((cle) => {
    if (!noeud[cle] || typeof noeud[cle] !== "object") noeud[cle] = {}
    noeud = noeud[cle]
  })
  noeud[dernier] = valeur
  return cible
}

// « Le serveur n'avait rien » et « le serveur avait `null` » ne sont pas la même
// chose (`sketch.active` vaut null quand aucun croquis n'est actif) : la réponse
// porte donc `present` à côté de la valeur, et jamais `undefined` tout court.
function valeurAuChemin(source, chemin) {
  let noeud = source
  for (const cle of chemin) {
    if (!noeud || typeof noeud !== "object" || !(cle in noeud)) return { present: false }
    noeud = noeud[cle]
  }
  return { present: true, valeur: noeud }
}

function memeValeur(a, b) {
  if (a.present !== b.present) return false
  return JSON.stringify(a.valeur ?? null) === JSON.stringify(b.valeur ?? null)
}

// La file vit dans le `localStorage`, sous une clé PAR DESIGN : rien à trier au
// rejeu, et deux chantiers ouverts ne se marchent pas dessus.
function lireFile(cle) {
  try {
    const brut = JSON.parse(window.localStorage.getItem(cle))
    return Array.isArray(brut) ? brut : []
  } catch {
    return []
  }
}

function ecrireFile(cle, entrees) {
  try {
    if (entrees.length === 0) window.localStorage.removeItem(cle)
    else window.localStorage.setItem(cle, JSON.stringify(entrees.slice(-MAX_ENTREES)))
  } catch {
    // Navigation privée, quota plein : on retombe sur le comportement d'avant
    // #1227 — le `pagehide` en `keepalive`, sans garantie. Jamais une erreur
    // visible pour un réglage de vue.
  }
}

export default class ConceptioPreferences {
  // `servi` — l'état que le SERVEUR vient de rendre pour ce design. C'est la
  // référence du trois-voies : sans lui, une file rejouée ne saurait pas si la
  // valeur qu'elle écrase est encore celle sur laquelle le geste a été posé.
  constructor({ url, conceptId, designId, delay = DELAI, servi = {} }) {
    this.url = url
    this.conceptId = conceptId
    this.designId = designId
    this.delay = delay
    this.pending = {}
    this.timer = null
    this.enVol = 0
    this.servi = fusionner({}, servi || {})
    // L'entrée de file qui porte le `pending` du moment — nulle quand il n'y a
    // rien à devoir.
    this.idCourant = null
    this._online = () => this.flush()
    this._pagehide = () => this.flush({ keepalive: true })
    window.addEventListener("online", this._online)
    window.addEventListener("pagehide", this._pagehide)
    magasins.add(this)
  }

  // « Il reste quelque chose à ranger » — la question que pose `rangement`.
  enAttente() {
    return this.timer !== null || this.enVol > 0 || Object.keys(this.pending).length > 0
  }

  get storageKey() {
    return `conceptio:layers:${this.designId || "0"}`
  }

  // La file d'envoi. Voisine du miroir, mais elle ne dit pas la même chose : le
  // miroir dit « voici l'état sur cet appareil », la file dit « voici ce que le
  // serveur me doit encore ».
  get cleFile() {
    return `conceptio:sortie:${this.designId || "0"}`
  }

  stop() {
    window.removeEventListener("online", this._online)
    window.removeEventListener("pagehide", this._pagehide)
    magasins.delete(this)
    // Même raison qu'au `pagehide` : un contrôleur qu'on démonte pendant le
    // silence emporterait le geste avec lui.
    this.flush({ keepalive: true })
  }

  // Le miroir local : écrit à chaque geste, relu UNIQUEMENT quand la page est
  // servie sans réseau (voir `mirror()`). En ligne, l'état vient du HTML rendu
  // par le serveur — le relire ici rendrait le clignotement qu'ISC-1214 supprime.
  mirror() {
    try {
      return JSON.parse(window.localStorage.getItem(this.storageKey)) || {}
    } catch {
      return {}
    }
  }

  writeMirror(delta) {
    try {
      window.localStorage.setItem(this.storageKey, JSON.stringify(fusionner(this.mirror(), delta)))
    } catch {
      // Navigation privée, quota plein : le serveur reste la vérité, et c'est
      // lui qui rendra l'état au prochain chargement.
    }
  }

  merge(delta) {
    fusionner(this.pending, delta)
    this.writeMirror(delta)
    this.poserEnFile()
    this.schedule()
  }

  schedule() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.flush(), this.delay)
  }

  flush({ keepalive = false } = {}) {
    clearTimeout(this.timer)
    this.timer = null
    if (!this.url || !this.conceptId) return
    const charge = this.pending
    if (Object.keys(charge).length === 0) return
    this.pending = {}
    this.enVol += 1

    // #1227 — L'ENTRÉE QUI PORTAIT CE `pending` EST DÉJÀ EN FILE (posée au
    // geste) : elle porte maintenant la charge en vol, et elle n'en sortira que
    // sur un acquittement — ou sur un refus définitif. Une reprise après échec
    // la reprend plutôt que d'en empiler une seconde pour le même geste.
    const id = this.idCourant || nouvelId()
    this.idCourant = null

    const jeton = document.querySelector('meta[name="csrf-token"]')?.content
    fetch(this.url, {
      method: "PATCH",
      keepalive,
      headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": jeton || "" },
      body: JSON.stringify({ concept_id: this.conceptId, preferences: charge })
    }).then((reponse) => {
      // Un refus DÉFINITIF (403, 404) ne se rejoue pas : le remettre en file
      // ferait une boucle. Le miroir local garde le geste pour cet appareil.
      if (!reponse.ok && reponse.status >= 500) return this.replay(charge, id)
      // Le compteur ne bouge QUE sur un acquittement : il dit ce qui est rangé
      // au serveur, pas ce qui a été tenté. Et c'est le SEUL endroit d'où une
      // entrée sort de la file — avec le refus définitif, juste en dessous.
      if (reponse.ok) {
        rangement.rangees += 1
        fusionner(this.servi, charge)
      }
      this.retirerDeLaFile(id)
    }).catch(() => this.replay(charge, id))
      // `replay` a déjà réarmé la minuterie quand il y a lieu : `enAttente` ne
      // repasse donc jamais à faux entre l'échec et la reprise.
      .finally(() => { this.enVol -= 1 })
  }

  replay(charge, id = null) {
    this.pending = fusionner(fusionner({}, charge), this.pending)
    // Un geste posé PENDANT le vol a déjà son entrée : la charge reprise la
    // rejoint dans `pending`, et l'entrée en vol n'a plus lieu d'être — sans
    // quoi elle resterait en file sans que personne ne l'acquitte jamais.
    if (id && this.idCourant && this.idCourant !== id) this.retirerDeLaFile(id)
    else this.idCourant = id || this.idCourant
    this.poserEnFile()
    this.schedule()
  }

  // ── LA FILE ───────────────────────────────────────────────────────────────

  // L'entrée qui porte ce que le serveur doit encore. Écrite AU GESTE, pas à
  // l'envoi — voir l'en-tête : un onglet tué pendant le silence de 400 ms ne
  // laisserait rien derrière lui.
  poserEnFile() {
    if (Object.keys(this.pending).length === 0) return
    this.idCourant = this.idCourant || nouvelId()
    this.mettreEnFile({ id: this.idCourant, patch: this.pending, avant: this.baseDe(this.pending), at: Date.now() })
  }

  mettreEnFile(entree) {
    const entrees = lireFile(this.cleFile).filter((e) => e && e.id !== entree.id)
    entrees.push(entree)
    ecrireFile(this.cleFile, entrees)
  }

  retirerDeLaFile(id) {
    ecrireFile(this.cleFile, lireFile(this.cleFile).filter((e) => e && e.id !== id))
  }

  // L'état servi pour chacune des feuilles que ce geste touche : c'est le
  // « avant » du trois-voies, et il se lit ici et nulle part ailleurs.
  baseDe(charge) {
    const base = {}
    feuilles(charge).forEach(([chemin]) => { base[chemin.join("/")] = valeurAuChemin(this.servi, chemin) })
    return base
  }

  // ── LE REJEU, AU CHARGEMENT SUIVANT ───────────────────────────────────────
  //
  // Appelé UNE FOIS par page, par le magasin qui connaît tout l'état servi (le
  // canvas) : la file est celle du design, pas celle d'un magasin, et arbitrer
  // une feuille qu'on ne saurait pas comparer serait pire que de ne rien faire.
  //
  // Ce qui survit à l'arbitrage repart comme un geste ordinaire — même file,
  // même acquittement, mêmes reprises. Il n'y a pas deux chemins d'écriture.
  rejouerLaFile() {
    // Sans route ni concept, il n'y a personne à qui rendre la file : on la
    // laisse intacte pour la page qui saura, plutôt que de la vider en silence.
    if (!this.url || !this.conceptId) return 0
    const entrees = lireFile(this.cleFile)
    if (entrees.length === 0) return 0

    const maintenant = Date.now()
    let feuillesReprises = 0
    entrees.forEach((entree) => {
      if (!entree || typeof entree !== "object") return
      if (maintenant - Number(entree.at || 0) > AGE_MAX_FILE) return

      feuilles(entree.patch).forEach(([chemin, valeur]) => {
        const attendu = (entree.avant || {})[chemin.join("/")] || { present: false }
        // LE SERVEUR A BOUGÉ DEPUIS LE GESTE : un autre onglet, une autre
        // machine. Il gagne, la feuille est abandonnée — c'est exactement ce
        // qu'une file rejouée n'a pas le droit de ressusciter.
        if (!memeValeur(attendu, valeurAuChemin(this.servi, chemin))) return
        poserFeuille(this.pending, chemin, valeur)
        feuillesReprises += 1
      })
    })

    // La file est reprise en main dans la MÊME tâche que l'entrée qui la
    // remplace : rien ne peut mourir entre les deux, et ce qui repart est de
    // nouveau couvert par la file avant même que la requête ne parte.
    ecrireFile(this.cleFile, [])
    if (feuillesReprises === 0) return 0

    this.poserEnFile()
    this.flush()
    return feuillesReprises
  }
}
