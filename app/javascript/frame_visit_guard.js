// #1367 — LE CLIC QUI DISPARAÎT APRÈS UN FILTRAGE EN FRAME « ADVANCE ».
//
// Une personne filtre une liste, clique aussitôt sur un lien qui quitte la page
// — et rien ne se passe. Pas d'erreur, pas de trace : elle reclique, et se croit
// maladroite. C'est le pire genre de défaut, et il a une cause exacte.
//
// LA MÉCANIQUE, mesurée à la milliseconde (#1366, turbo-rails 2.0.23). Quand une
// frame navigue avec `turbo_action: "advance"`, `FrameController#loadFrameResponse`
// fait ceci, DANS CET ORDRE :
//
//     changeHistory()            l'URL avance — AVANT le rendu
//     await view.render(...)     le contenu de la frame est échangé   ← l'écran est à jour ICI
//     this.complete = true
//     frameRendered / frameLoaded
//     await fetchResponseLoaded  → session.visit(frame.src, …)        ← SA visite Drive, différée
//
// Cette dernière visite est posée par `proposeVisitIfNavigatedWithAction` : elle
// ne rend rien (`willRender: false`) et ne touche pas l'historique
// (`updateHistory: false`, `changeHistory()` l'a déjà fait). Son seul travail est
// d'enregistrer dans la SESSION l'état de la page filtrée — l'instantané de cache
// et l'identifiant de restauration — pour que le retour arrière et le
// rechargement retrouvent la liste telle qu'on la voit.
//
// Or `Navigator#startVisit` commence par `stop()`, qui ANNULE la visite en cours.
// Une navigation pleine page partie entre le rendu et cette dernière ligne EST la
// visite en cours : elle disparaît. Relevé, Chrome headless :
//
//     124 ms  la frame tient son résultat — l'écran est à jour
//     203 ms  clic sur un lien pleine page → turbo:visit /contacto/contacts
//     206 ms  la visite différée de la frame part  → stop()
//     218 ms  turbo:load sur l'URL FILTRÉE — la navigation du clic a disparu
//
// La fenêtre fait ~130 ms sans charge, et elle s'élargit sous charge.
//
// LA PARADE : la visite différée ne s'impose plus à une navigation en vol.
//
// On l'EMPÊCHE D'ANNULER plutôt que de rejouer le clic après coup : rejouer
// demande de retenir l'intention (quel lien, quelle méthode, quel modificateur),
// de la remettre en route sans la dédoubler, et laisse à l'écran une page
// intermédiaire que personne n'a demandée. Ne pas annuler ne demande rien de tout
// ça : le clic n'est jamais perdu, donc il n'y a rien à retrouver.
//
// CE QUE LA PARADE PRÉSERVE. Elle ne supprime PAS la visite différée — sans elle,
// l'historique et le rechargement de l'état filtré cassent. Elle la saute dans le
// SEUL cas où son travail n'a plus de destinataire : une navigation pleine page
// est déjà en vol, donc la page qu'il s'agissait d'enregistrer est sur le point
// d'être remplacée, et la visite qui la remplace écrit elle-même l'état de
// session. Rien n'est perdu ; seule l'annulation l'est.
//
// PORTÉE : le socle, donc les HUIT gabarits qui déclarent `turbo_action:
// "advance"` (`rg 'turbo_action: "advance"' app/views app/helpers`) — et tous
// ceux qui viendront. Une parade recopiée gabarit par gabarit serait une dette :
// le défaut est dans l'enchaînement de Turbo, pas dans une vue.
//
// EN AMONT : le comportement vient de Turbo lui-même, pas d'un mauvais usage —
// voir la section « Notes » de la PR.

import { Turbo } from "@hotwired/turbo-rails"

// La signature d'une visite différée de frame, telle que Turbo la construit dans
// `proposeVisitIfNavigatedWithAction`. Les deux drapeaux ensemble : `willRender:
// false` seul se retrouve ailleurs dans Turbo, la paire non.
export function estUneVisiteDeFrameDifferee(options) {
  return Boolean(options) && options.willRender === false && options.updateHistory === false
}

// « Est-ce que partir maintenant tuerait une navigation que quelqu'un a
// demandée ? ». `navigator.currentVisit` n'existe QUE tant qu'une visite est en
// vol : `Navigator#visitCompleted` la supprime. On exclut les visites qui ne
// rendent rien — une visite différée de frame n'est pas une navigation, et deux
// frames qui s'enchaînent doivent continuer de se remplacer l'une l'autre.
export function annuleraitUneNavigationEnVol(visiteEnCours) {
  if (!visiteEnCours) return false

  return visiteEnCours.state === "started" && visiteEnCours.willRender !== false
}

// Pose le garde sur `session.visit` — le seul passage par lequel Turbo propose
// une visite, celle de la frame comme celle d'un clic. Idempotent : un second
// appel ne réempile pas un garde par-dessus le premier.
export function poserLeGardeDeVisiteDeFrame(session, navigateur) {
  if (session.gardeDeVisiteDeFrame) return session.gardeDeVisiteDeFrame

  const visiterSansGarde = session.visit.bind(session)
  let sautees = 0

  session.visit = function (location, options = {}) {
    if (estUneVisiteDeFrameDifferee(options) && annuleraitUneNavigationEnVol(navigateur.currentVisit)) {
      sautees += 1
      return
    }

    return visiterSansGarde(location, options)
  }

  // Le compteur n'est pas de la décoration : c'est ce qui permet à un banc de
  // dire « le garde a mordu ICI » plutôt que de déduire son effet d'un écran.
  session.gardeDeVisiteDeFrame = {
    visiterSansGarde,
    get sautees() {
      return sautees
    }
  }

  return session.gardeDeVisiteDeFrame
}

poserLeGardeDeVisiteDeFrame(Turbo.session, Turbo.navigator)
