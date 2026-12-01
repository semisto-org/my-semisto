// Garder la position de défilement après une action sur la page.
//
// 2026-11-03 (Michael) : un boost ou un « Suivi » ne ramène plus en haut de page.
// 2026-11-27 (Michael) : « ne pas remonter sur la page quand on clique sur boost
// ou autre (toute autre action JS) ». La règle devient GLOBALE.
//
// Ces gestes sont des `button_to` (ou des liens `data-turbo-method`) : le
// serveur répond par une redirection vers la page d'où l'on vient, et Turbo la
// rend comme une nouvelle visite, donc défilée tout en haut. On lisait un
// commentaire au milieu du fil, on le boostait, et il fallait le retrouver.
//
// Toute soumission de formulaire qui n'est PAS un GET note, au moment de
// partir, la position de la fenêtre et celle de chaque boîte défilante qui
// porte un `id` (le fil d'un salon, d'un message direct, d'un fil de
// discussion). Si la réponse retombe sur la MÊME page, ces positions sont
// remises dès le rendu, avant que l'écran ne soit repeint : on ne voit pas le
// saut.
//
// Ne sont PAS concernés :
// - un GET (recherche, filtres) : c'est une autre vue, elle s'ouvre en haut ;
// - une redirection vers une autre page (chemin différent) ;
// - une redirection vers une ancre (`#comment_42`) : Turbo y descend, c'est
//   voulu (le commentaire qu'on vient de poster) ;
// - un formulaire qui vit dans une frame ou répond en Turbo Stream : la page
//   ne bouge pas de toute façon ;
// - un formulaire (ou un de ses parents) marqué `data-preserve-scroll="false"`.
//
// Si la page revient avec un message (flash) resté hors de vue, en haut, il
// est détaché et flotte en haut de l'écran le temps d'être lu : garder la
// position ne doit pas cacher le « Enregistré » ou l'erreur.
//
// Une note qui n'a pas servi expire : elle ne doit jamais rattraper une
// navigation sans rapport.
const EXPIRY_MS = 10_000
const FLOATING_FLASH_MS = 5_000

let pending = null

// Les boîtes à remettre : toute boîte portant un `id` qui n'est pas à sa
// position de départ (scrollTop 0 = en haut, ou en bas pour un fil en
// `column-reverse`). Une boîte au départ n'a rien à retrouver.
function scrolledBoxes() {
  return Array.from(document.querySelectorAll("[id]"))
    .filter((node) => node.scrollTop !== 0)
    .map((node) => ({ id: node.id, top: node.scrollTop }))
}

function submissionMethod(event, form) {
  const fromTurbo = event.detail?.formSubmission?.method
  if (fromTurbo) return String(fromTurbo).toLowerCase()
  return (form.getAttribute("method") || "get").toLowerCase()
}

function optedOut(form) {
  return form.closest("[data-preserve-scroll]")?.dataset.preserveScroll === "false"
}

// Une soumission ciblant une frame ne recharge pas la page.
function targetsFrame(form, submitter) {
  const target = submitter?.getAttribute("data-turbo-frame") || form.getAttribute("data-turbo-frame")
  if (target) return target !== "_top"
  const frame = form.closest("turbo-frame")
  return Boolean(frame && frame.getAttribute("target") !== "_top")
}

document.addEventListener("turbo:submit-start", (event) => {
  pending = null
  const form = event.target
  if (!(form instanceof HTMLFormElement)) return
  if (submissionMethod(event, form) === "get") return
  if (optedOut(form)) return
  if (targetsFrame(form, event.detail?.formSubmission?.submitter)) return

  pending = {
    path: window.location.pathname,
    x: window.scrollX,
    y: window.scrollY,
    boxes: scrolledBoxes(),
    at: Date.now()
  }
})

document.addEventListener("turbo:submit-end", (event) => {
  const response = event.detail?.fetchResponse
  // Un échec, ou une réponse en Turbo Stream : aucune visite ne suivra.
  if (!event.detail?.success || (response && !response.redirected)) pending = null
})

// Le message serait en haut, hors de vue, une fois la position remise : il
// flotte en haut de l'écran, puis s'efface. Il reste dans le DOM (lecteurs
// d'écran, `role=status|alert`). On le sort du flux AVANT de remettre la
// position : le contenu retrouve ainsi exactement la place qu'il avait.
function floatFlashesAbove(y) {
  document.querySelectorAll(".t-toast").forEach((toast) => {
    const bottom = toast.getBoundingClientRect().bottom + window.scrollY
    if (bottom > y) return

    toast.classList.add("is-floating")
    setTimeout(() => toast.classList.remove("is-open"), FLOATING_FLASH_MS)
    setTimeout(() => toast.remove(), FLOATING_FLASH_MS + 600)
  })
}

document.addEventListener("turbo:load", () => {
  const saved = pending
  pending = null
  if (!saved || Date.now() - saved.at > EXPIRY_MS) return
  if (saved.path !== window.location.pathname) return
  if (window.location.hash) return

  floatFlashesAbove(saved.y)
  window.scrollTo(saved.x, saved.y)
  saved.boxes.forEach(({ id, top }) => {
    const box = document.getElementById(id)
    if (box) box.scrollTop = top
  })
})
