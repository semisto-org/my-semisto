import { Controller } from "@hotwired/stimulus"

// Le composer de chat, relevé sur leur salon le 2026-08-01. Leur éditeur porte
// `data-behavior="chat_speak rich_text_editor submit_on_control_enter drop_zone"` :
// chez eux **Entrée fait un retour à la ligne** et **Ctrl/⌘+Entrée envoie**.
//
// Michael, 2026-10-06 : « active l'envoi du message lorsque l'utilisateur
// appuie <Enter> (on va imiter Slack au maximum) ». Le geste est donc désormais
// celui de Slack : **Entrée envoie**, **Maj+Entrée va à la ligne** —
// ⌘/Ctrl+Entrée envoie toujours. Voir `submitOnEnter`.
//
// #597 — le champ n'est plus une zone de texte mais un `<lexxy-editor>`, le même
// éditeur riche que le leur. Trois conséquences pour ce contrôleur :
//
//   — `value` n'est plus une chaîne mais du HTML ; « le champ est-il vide ? » se
//     lit sur `isBlank`, que Lexxy expose (`<p><br></p>` n'est PAS vide au sens
//     d'une chaîne, et c'est exactement ce que rend un éditeur qu'on vient de
//     vider) ;
//   — la hauteur suit le contenu toute seule : un `contenteditable` grandit, là
//     où une zone de texte demandait un `scrollHeight` recopié à chaque frappe.
//     Le PLAFOND de hauteur passe en CSS (`chat_editor.css`), où était `max-h-40` ;
//   — l'élément n'existe comme éditeur qu'APRÈS le chargement de Lexxy. Tout ce
//     qui suit fonctionne donc aussi sur un élément non promu, et ne s'appuie
//     jamais sur une API qui pourrait ne pas être là.
export default class extends Controller {
  static targets = ["field", "send", "controls", "enAttente"]
  // Le fil dans lequel la flèche haut cherche « ma dernière ligne ». Le chat
  // reste le défaut ; les pings (registre chat, 2026-08-17) passent le leur.
  // `draftKey` : la clé du brouillon de CETTE conversation (voir « Le
  // brouillon », plus bas). Vide, le composer ne garde rien.
  static values = { listId: { type: String, default: "campfire_lines" }, draftKey: { type: String, default: "" } }

  // #867 — le bouton « Envoyer » est désormais VISIBLE à toute largeur (Michael,
  // 2026-08-24). Il doit donc être inerte quand il n'y a rien à envoyer : sinon
  // on offre un clic qui produit un 422, et l'écran ne le dit pas
  // (Sentry TERRANOVA-2026-V / -B, 3 utilisateurs).
  //
  // Le garde est posé au `connect` ET à chaque frappe : au chargement, le
  // composer est vide, c'est-à-dire exactement l'état où le clic échoue.
  //
  // Le déclencheur est `lexxy:change`, pas `input` : mesuré le 2026-08-25,
  // l'événement `input` ne franchit PAS l'éditeur — le bouton restait
  // désactivé alors que le texte était bien saisi. `input` est gardé en second
  // pour les surfaces où le champ n'est pas un éditeur riche.
  //
  // Il tolère l'éditeur NON ENCORE PROMU : `#estVide` retombe sur `value` tant
  // que Lexxy n'a pas pris la main, et un `send` absent n'est pas une erreur —
  // les autres surfaces de ce contrôleur n'en ont pas.
  refreshSend() {
    if (!this.hasSendTarget) return

    const rienAEnvoyer = this.#estVide(this.fieldTarget) && !this.#pieceJointeEnAttente()
    this.sendTargets.forEach((b) => { b.disabled = rienAEnvoyer })
  }

  // Le garde-brouillon, branché sur les mêmes événements que `refreshSend`
  // (`lexxy:change`, `input`) : chaque frappe met le brouillon à jour.
  memorize() {
    this.refreshSend()
    this.#memoriserBrouillon()
  }

  connect() {
    // Une note vocale est un envoi légitime à elle seule. Le micro annonce son
    // enregistrement par un `change` sur son champ caché ; on l'écoute ici
    // plutôt que dans chaque vue, pour que salons et pings en profitent.
    this.surChangementVocal = (event) => {
      if (event.target.matches?.("[data-voice-recorder-target=input]")) this.refreshSend()
    }
    this.element.addEventListener("change", this.surChangementVocal)
    this.#restaurerBrouillon()
    this.refreshSend()
    this.#suivreLaReserve()
  }

  disconnect() {
    this.field?.removeEventListener?.("lexxy:initialize", this.surInitialisation)
    this.#retirerEnAttente()
    this.element.removeEventListener("change", this.surChangementVocal)
    this.observateurReserve?.disconnect()
  }

  // Entrée envoie, comme Slack (Michael, 2026-10-06). Branché en CAPTURE sur le
  // `<lexxy-editor>` (`keydown->chat-composer#submitOnEnter:capture`) : Lexical
  // écoute la touche sur son `[contenteditable]`, un enfant, et y insère le
  // paragraphe lui-même. En phase de bulle on arriverait après lui — le message
  // partirait avec une ligne vide en trop.
  //
  // Entrée reste un retour à la ligne quand :
  //   — Maj ou Alt est tenu (le geste Slack pour écrire sur plusieurs lignes) ;
  //   — une composition IME est en cours (accents, japonais…) : Entrée valide
  //     le caractère, pas le message ;
  //   — le menu @mention est ouvert : Entrée y choisit la personne
  //     (`hasOpenPrompt`, exposé par Lexxy) ;
  //   — l'écran est tactile : sur mobile, Slack garde Entrée pour la ligne
  //     et envoie par le bouton, qui y est toujours visible.
  // ⌘/Ctrl+Entrée envoie toujours, partout.
  submitOnEnter(event) {
    if (event.key !== "Enter" || event.isComposing || event.keyCode === 229) return
    if (event.shiftKey || event.altKey) return

    const raccourci = event.metaKey || event.ctrlKey
    if (!raccourci) {
      if (this.fieldTarget.hasOpenPrompt) return
      if (window.matchMedia?.("(pointer: coarse)").matches) return
    }

    event.preventDefault()
    event.stopPropagation()
    if (this.#estVide(this.fieldTarget) && !this.#pieceJointeEnAttente()) return

    this.element.requestSubmit()
  }

  // Flèche haut = modifier sa dernière ligne. Relevé sur leur éditeur :
  // `keydown.up->chat--room#editLastLine`.
  //
  // Seulement quand le champ est VIDE : depuis qu'il accepte plusieurs lignes,
  // la flèche haut doit d'abord servir à déplacer le curseur dans ce qu'on est
  // en train d'écrire. Un raccourci qui volerait cette touche rendrait un
  // message de trois lignes impossible à relire.
  async editLastLine(event) {
    if (event.key !== "ArrowUp" || event.metaKey || event.ctrlKey || event.altKey) return
    if (!this.#estVide(this.fieldTarget)) return

    // Cherché dans le fil du salon, pas dans la page : le repère doit désigner
    // une ligne de CETTE conversation.
    const fil = document.getElementById(this.listIdValue)
    const menus = fil ? fil.querySelectorAll("[data-own-line]") : []
    const last = menus[menus.length - 1]
    if (!last) return

    event.preventDefault()
    last.open = true
    // Dans la Messagerie, le menu arrive à son ouverture (2026-10-28) : on
    // attend qu'il soit là avant d'y chercher le champ.
    const cadre = last.querySelector("turbo-frame[src]")
    if (cadre && !last.querySelector("lexxy-editor")) {
      cadre.loading = "eager"
      await cadre.loaded
    }
    const field = last.querySelector("lexxy-editor, input[type=text], textarea")
    if (!field) return
    field.focus()
    // Une zone de texte veut qu'on place le curseur à la fin ; un éditeur riche
    // le fait lui-même en prenant le focus.
    if (typeof field.setSelectionRange === "function") {
      field.setSelectionRange(field.value.length, field.value.length)
    }
  }

  // Michael, 2026-10-09 : « le message reste affiché dans l'input, puis
  // apparaît dans la conversation, puis disparaît de l'input. Pendant un court
  // instant, il est visible en double. Lorsque l'envoi part, ça doit être
  // fluide. » On n'attend donc plus la réponse du serveur pour vider le champ :
  // on le vide DÈS le départ (`turbo:submit-start`) et le message se pose tout
  // de suite dans le fil, en attente, à la place exacte où la vraie ligne va
  // arriver — comme Slack.
  //
  // Vider ici ne retire rien à l'envoi : Turbo a déjà lu le formulaire
  // (`buildFormData`, dans le constructeur de `FormSubmission`) avant d'émettre
  // `turbo:submit-start`. Les pièces jointes, elles, restent dans l'aperçu
  // jusqu'à la fin : un téléversement prend du temps et l'aperçu le montre.
  depart() {
    this.brouillon = this.fieldTarget.value
    const vide = this.#estVide(this.fieldTarget)
    this.fieldTarget.value = ""
    this.#oublierBrouillon()
    this.refreshSend()
    if (!vide) this.#poserEnAttente(this.brouillon)
  }

  // La fin de l'envoi. Réussi : rien à faire — la vraie ligne remplace celle en
  // attente (diffusion ou rendu de la page). Échoué : le texte revient dans le
  // champ, rien ne se perd.
  reset(event) {
    if (event?.detail?.success === false) {
      this.#retirerEnAttente()
      if (this.brouillon !== undefined && this.#estVide(this.fieldTarget)) this.fieldTarget.value = this.brouillon
      this.#memoriserBrouillon()
      this.refreshSend()
    } else {
      // Filet : si la vraie ligne n'arrive jamais (diffusion perdue, rendu
      // ailleurs), la ligne en attente ne reste pas indéfiniment.
      clearTimeout(this.minuteurAttente)
      this.minuteurAttente = setTimeout(() => this.#retirerEnAttente(), 10000)
    }
    this.brouillon = undefined
  }

  // La ligne en attente : le gabarit `shared/ligne_en_attente`, rendu côté
  // serveur avec MON avatar et MON nom, rempli du texte qu'on vient d'envoyer.
  // `data-auteur`/`data-at` la font regrouper par la Messagerie comme la vraie
  // (une suite de messages perd son avatar) : à l'arrivée de la vraie ligne,
  // rien ne bouge à l'écran.
  #poserEnAttente(html) {
    const fil = document.getElementById(this.listIdValue)
    if (!this.hasEnAttenteTarget || !fil) return

    this.#retirerEnAttente()
    const ligne = this.enAttenteTarget.content.firstElementChild.cloneNode(true)
    ligne.dataset.at = String(Date.now())
    ligne.querySelector("[data-chat-pending-body]")?.append(...this.#contenuSur(html))

    // En `column-reverse` (salons, pings) le plus récent est le PREMIER enfant ;
    // dans le panneau d'un fil, le dernier.
    const inverse = getComputedStyle(fil).flexDirection === "column-reverse"
    inverse ? fil.prepend(ligne) : fil.append(ligne)
    this.ligneEnAttente = ligne

    // Dès qu'une autre ligne entre dans le fil — la nôtre, diffusée —, celle en
    // attente s'efface. Le rappel d'un MutationObserver passe avant le rendu :
    // les deux ne sont jamais à l'écran ensemble.
    this.observateurFil = new MutationObserver((mutations) => {
      const arrivee = mutations.some((m) => Array.from(m.addedNodes).some((n) => n.nodeType === Node.ELEMENT_NODE && n !== ligne))
      if (arrivee) this.#retirerEnAttente()
    })
    this.observateurFil.observe(fil, { childList: true })
  }

  #retirerEnAttente() {
    clearTimeout(this.minuteurAttente)
    this.observateurFil?.disconnect()
    this.observateurFil = null
    this.ligneEnAttente?.remove()
    this.ligneEnAttente = null
  }

  // Le HTML de l'éditeur, lu dans un `<template>` (inerte : rien ne s'y charge
  // ni ne s'y exécute) et débarrassé de ce qui pourrait agir. C'est notre
  // propre texte, affiché le temps d'un aller-retour ; le rendu qui fait foi
  // est celui du serveur.
  #contenuSur(html) {
    const gabarit = document.createElement("template")
    gabarit.innerHTML = html
    gabarit.content.querySelectorAll("script, style, iframe, object, embed, link, meta").forEach((n) => n.remove())
    gabarit.content.querySelectorAll("*").forEach((n) => {
      for (const attribut of Array.from(n.attributes)) {
        const nom = attribut.name.toLowerCase()
        if (nom.startsWith("on") || (["href", "src", "xlink:href"].includes(nom) && /^\s*javascript:/i.test(attribut.value))) {
          n.removeAttribute(attribut.name)
        }
      }
    })
    return Array.from(gabarit.content.childNodes)
  }

  // ISC-595 — depuis l'aperçu avant envoi, une image seule est un message
  // légitime : le champ est vide mais un fichier attend dans le composer, et
  // ⌘+Entrée doit l'envoyer. Sur desktop il n'y a AUCUN bouton Envoyer visible
  // (parité relevée) : sans cette clause, une pièce jointe sans texte serait
  // tout simplement inenvoyable au clavier.
  //
  // Une note vocale enregistrée compte aussi : sans elle, « Envoyer » restait
  // désactivé après l'enregistrement et rien ne partait.
  #pieceJointeEnAttente() {
    const champs = this.element.querySelectorAll(
      "[data-attachment-preview-target=input], [data-voice-recorder-target=input]"
    )
    return Array.from(champs).some((input) => input.files && input.files.length)
  }

  // Michael, 2026-10-06 : « le texte passe sous les icônes de droite ». Les
  // contrôles flottent par-dessus l'extrémité du champ ; la réserve de droite
  // du texte doit donc valoir leur largeur RÉELLE, pas une constante recopiée
  // qui a déjà décroché une fois (« Envoyer » visible depuis #867, libellé
  // traduit, micro qui change d'état pendant l'enregistrement). On mesure la
  // rangée, du bord droit du formulaire à son bord gauche, plus une respiration
  // de 8 px, et on la pose en `--tn-chat-reserve` — que `chat_editor.css` lit.
  #suivreLaReserve() {
    if (!this.hasControlsTarget || typeof ResizeObserver === "undefined") return

    const poser = () => {
      const formulaire = this.element.getBoundingClientRect()
      const rangee = this.controlsTarget.getBoundingClientRect()
      if (rangee.width === 0) return

      const reserve = Math.ceil(formulaire.right - rangee.left) + 8
      this.element.style.setProperty("--tn-chat-reserve", `${reserve}px`)
    }

    this.observateurReserve = new ResizeObserver(poser)
    this.observateurReserve.observe(this.controlsTarget)
    poser()
  }

  // Le brouillon (Michael, 2026-11-26) : « je commence à écrire un message, je
  // dois vérifier quelque chose sur My Semisto, je ferme la messagerie […] et
  // mon message en cours d'écriture a disparu ». Le texte en cours est donc
  // gardé dans le navigateur, par personne et par conversation (la clé vient
  // du serveur : `messaging_draft_key`), et revient quand le composer renaît :
  // panneau de My Bar rouvert, page /messaging rechargée, fil rouvert.
  // Il s'efface dès que le message part ; un envoi refusé le remet.
  //
  // Le navigateur, pas le serveur : le brouillon est un confort personnel, et
  // le garder là ne coûte aucune requête par frappe. Un stockage refusé
  // (navigation privée, quota) ne casse rien : le composer marche comme avant.
  //
  // Lexxy peut ne pas être encore chargé au `connect` : on pose alors le texte
  // dans l'attribut `value`, que l'éditeur lit en naissant, et on le reprend à
  // `lexxy:initialize` au cas où il serait né entre-temps. On n'écrit JAMAIS
  // depuis un éditeur non promu : sa valeur y paraît vide, et l'écrire
  // effacerait le brouillon qu'on s'apprête à restaurer.
  #restaurerBrouillon() {
    const brouillon = this.#lireBrouillon()
    if (!brouillon || !this.hasFieldTarget) return

    const champ = this.fieldTarget
    this.field = champ
    if (this.#estPromu(champ)) {
      champ.value = brouillon
    } else {
      champ.setAttribute("value", brouillon)
      this.surInitialisation = () => {
        if (champ.value !== brouillon) champ.value = brouillon
        this.refreshSend()
      }
      champ.addEventListener("lexxy:initialize", this.surInitialisation, { once: true })
    }
  }

  #memoriserBrouillon() {
    if (!this.draftKeyValue || !this.hasFieldTarget || !this.#estPromu(this.fieldTarget)) return

    if (this.#estVide(this.fieldTarget)) return this.#oublierBrouillon()
    try {
      localStorage.setItem(this.draftKeyValue, JSON.stringify({ html: this.fieldTarget.value, at: Date.now() }))
    } catch (_) { /* stockage refusé : rien à garder */ }
  }

  #oublierBrouillon() {
    if (!this.draftKeyValue) return
    try { localStorage.removeItem(this.draftKeyValue) } catch (_) { /* rien */ }
  }

  // Un brouillon de plus de 30 jours est oublié : revenir sur un message
  // commencé le mois dernier surprendrait plus qu'il n'aiderait.
  #lireBrouillon() {
    if (!this.draftKeyValue) return null
    try {
      const garde = JSON.parse(localStorage.getItem(this.draftKeyValue) || "null")
      if (!garde?.html) return null
      if (Date.now() - Number(garde.at || 0) > 30 * 24 * 3600 * 1000) {
        this.#oublierBrouillon()
        return null
      }
      return garde.html
    } catch (_) {
      return null
    }
  }

  #estPromu(champ) {
    return champ.localName !== "lexxy-editor" || Boolean(champ.editor)
  }

  // « Vide » au sens de l'utilisateur, pas au sens de la chaîne. Lexxy le sait
  // (`isBlank` regarde le texte, pas le balisage) ; sur un élément pas encore
  // promu ou sur une zone de texte, on retombe sur la valeur.
  #estVide(champ) {
    if ("isBlank" in champ) return champ.isBlank

    return String(champ.value ?? "").trim() === ""
  }
}
