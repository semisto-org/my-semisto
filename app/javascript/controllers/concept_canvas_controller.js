import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"
import ConceptioPreferences from "conceptio_preferences"
import { applyPose, poseOf, WORLD_W, WORLD_H } from "background_pose"

// 7b.4-V1 T2 (ISC-495 socle) — le canvas de l'éditeur Conception : caméra
// (pan/zoom), outils, tracé patch/eau/accès, pose structure/faune, sélection
// et édition de sommets. Le serveur reste la vérité : un tracé terminé part en
// POST (formulaires cachés + requestSubmit — les clics synthétiques se perdent,
// pas les soumissions), un drag de sommet part en PATCH JSON (autosave).
export default class extends Controller {
  static targets = [
    "svg", "world", "draft", "handles", "help", "helpText", "saveState",
    "toolButton", "frame", "patchForm", "patchVertices",
    "featureForm", "featureKind", "featurePoints",
    "isolatedForm", "isolatedItemId", "isolatedX", "isolatedY",
    "scalePanel", "scaleDistance", "scaleForm",
    "scaleAx", "scaleAy", "scaleBx", "scaleBy", "scaleDistanceField",
    "annotationPanel", "annotationBody", "annotationForm",
    "annotationX", "annotationY", "annotationBodyField", "versionPanel", "presenceBar",
    "backgroundImage", "tileLayer", "sketchBar",
    "posePanel", "poseName", "poseScaleLabel", "poseOffsetLabel", "poseRotationLabel", "poseSuggestion",
    "offlineButton", "offlineGauge", "offlineGaugeBar", "offlineGaugeLabel",
    // #1322 — le rail gauche (calques + palette) et la poignée qui le rappelle.
    "rail", "railHandle",
    // #1384 (ISC-1483) — la liste des calques WASPA, repliable seule.
    "waspaLayerList"
  ]
  static values = {
    selected: String, zoom: Boolean, annotation: String, feature: String, marker: String, panelBase: String,
    reader: Boolean, readerToast: String,
    designId: String, userId: Number, userName: String, restoredToast: String,
    helpPatch: String, helpWater: String, helpAccess: String, helpScale: String, helpComment: String,
    saving: String, saved: String,
    conceptId: String, sketchCreateUrl: String,
    // #1192 — les préférences de calques de CETTE personne, servies rendues, et
    // l'URL où elles se rangent. `layerPrefs` porte les trois familles (waspa,
    // geo, sketch) : une seule mécanique pour tout l'éditeur.
    layerPrefsUrl: String, layerPrefs: Object,
    // #751 — le mode offline. `offlineTexts` porte TOUS les libellés en un seul
    // objet : dix `data-…-value` de plus sur l'élément racine ne se relisent
    // pas, et ces messages vont toujours ensemble.
    offlineTexts: Object
  }

  W = 1600
  H = 900
  DRAFT_KINDS = ["patch", "water", "access"]

  connect() {
    this.cam = { x: 0, y: 0, s: 1 }
    this.tool = "select"
    this.draftPoints = []
    this.panning = null
    this.dragVertex = null
    this.selectedEl = null
    this._move = (e) => this.onPointerMove(e)
    this._up = () => this.onPointerUp()
    this._key = (e) => this.onKey(e)
    // #709 — l'aperçu live d'orientation tourne le groupe de tuiles sans
    // toucher la caméra : le champ visible en repère local change quand même,
    // donc les tuiles doivent être recalculées.
    this._rotated = () => this.scheduleTiles()
    // #1193 (ISC-1223) — un seul tiroir de la bande basse ouvert à la fois.
    // `toggle` ne bulle pas : on l'écoute en CAPTURE sur la racine, une seule
    // fois, plutôt qu'un écouteur par `<details>` — le neuvième tiroir n'aura
    // rien à brancher.
    this._panelToggle = (e) => this.onPanelToggle(e)
    this.element.addEventListener("toggle", this._panelToggle, true)
    this._frameLoad = () => this.onSelectionFrameLoad()
    if (this.hasFrameTarget) this.frameTarget.addEventListener("turbo:frame-load", this._frameLoad)
    window.addEventListener("pointermove", this._move)
    window.addEventListener("pointerup", this._up)
    window.addEventListener("keydown", this._key)
    window.addEventListener("conceptio:background-rotated", this._rotated)
    // ISC-603/605 — les croquis : préférences personnelles (couleur, taille,
    // calque actif, yeux) rejouées au montage, patron ISC-554.
    this.sketch = { mode: "pen", color: "#1a1a1a", size: 5 }
    this.sketchLocal = new Map()
    this.sketchUndo = []
    this.sketchSaveTimers = new Map()
    this.immersive = false
    this._fullscreen = () => this.onFullscreenChange()
    document.addEventListener("fullscreenchange", this._fullscreen)
    this.prefs = new ConceptioPreferences({
      url: this.layerPrefsUrlValue, conceptId: this.conceptIdValue, designId: this.designIdValue,
      servi: this.layerPrefsValue || {}
    })
    // #1227 — CE QUI N'ÉTAIT PAS ARRIVÉ REPART ICI. Le vidage au `pagehide` en
    // perd quatre sur dix (mesuré) ; ce qui reste dû au serveur attend dans la
    // file persistante et se rejoue au chargement suivant. Ce magasin est le
    // seul à connaître TOUT l'état servi : c'est donc lui, et lui seul, qui
    // arbitre le rejeu contre ce que le serveur tient aujourd'hui.
    this.prefs.rejouerLaFile()
    this.loadSketchPrefs()
    // #1322 — le rail arrive DÉJÀ dans son état (classes rendues par le
    // serveur) : ceci n'apprend au contrôleur que ce que la page montre déjà,
    // et ne repeint que dans le seul cas où le HTML peut mentir — hors ligne.
    this.loadRailPref()
    // Le contour à largeur variable (perfect-freehand, vendorisé) se charge en
    // dynamique : personne ne le paie hors de l'éditeur. En attendant (ou s'il
    // échoue), les traits se rendent en polyligne simple — jamais d'écran nu.
    import("perfect-freehand")
      .then((m) => { this.freehand = m.getStroke; this.renderSketchLayers() })
      .catch(() => {})
    this.renderSketchLayers()
    this.paintSketchPanel()
    this.paintToolbar()
    // #751 — le mode offline se rétablit tout seul au montage s'il était actif
    // sur cet appareil, et rejoue ce qui reste en file si le réseau est revenu.
    this.setupOffline()
    if (this.selectedValue) {
      this.select(this.selectedValue)
      if (this.zoomValue && this.selectedEl) this.zoomToSelected()
    }
    this.connectPresence()
    // F2 — au retour de la pose (?feature=), le panneau s'ouvre : poser une
    // épingle de faune n'est pas fini tant qu'on n'a pas dit ce qu'on y a vu.
    if (this.featureValue) this.selectFeatureById(this.featureValue)
    // F1/F4 — ?marker= : le panneau du plant (pose d'un sujet isolé, numéro).
    if (this.markerValue) {
      const marker = this.worldTarget.querySelector(`[data-marker-id="${CSS.escape(this.markerValue)}"]`)
      if (marker) this.openSelectionFrame(marker.dataset.url)
    }
    // T7a — deep-link ?annotation= : fil dans le panneau + recentrage caméra.
    if (this.annotationValue) {
      const pin = this.worldTarget.querySelector(`[data-annotation-id="${CSS.escape(this.annotationValue)}"]`)
      if (pin) this.openSelectionFrame(pin.dataset.url)
      if (pin) this.centerOnPin(pin)
    }
  }

  disconnect() {
    window.removeEventListener("pointermove", this._move)
    window.removeEventListener("pointerup", this._up)
    window.removeEventListener("keydown", this._key)
    window.removeEventListener("conceptio:background-rotated", this._rotated)
    this.element.removeEventListener("toggle", this._panelToggle, true)
    if (this.hasFrameTarget) this.frameTarget.removeEventListener("turbo:frame-load", this._frameLoad)
    document.removeEventListener("fullscreenchange", this._fullscreen)
    this.flushSketchSaves()
    this.prefs?.stop()
    this.teardownOffline()
    clearTimeout(this.tileTimer)
    if (this.heartbeat) clearInterval(this.heartbeat)
    this.subscription?.unsubscribe()
    this.consumer?.disconnect()
  }

  // ── T7d (ISC-502) : présence, curseurs, mutations live ────────────────
  PRESENCE_COLORS = ["#5b5781", "#ef9b0d", "#2a6fdb", "#1f6b46", "#c8305e", "#7a4b8a"]
  colorFor(userId) { return this.PRESENCE_COLORS[Math.abs(userId) % this.PRESENCE_COLORS.length] }

  connectPresence() {
    if (!this.designIdValue) return
    this.peers = new Map()
    this.consumer = createConsumer()
    // Protocole SANS ÉTAT : chaque client bat « here » toutes les 3 s ;
    // est présent qui a battu dans les 10 dernières secondes. Aucun
    // join/reply à synchroniser — convergence par construction.
    this.subscription = this.consumer.subscriptions.create(
      { channel: "ConceptionChannel", design_id: this.designIdValue },
      {
        connected: () => this.subscription.perform("announce", { event: "here" }),
        received: (data) => this.onChannelMessage(data)
      }
    )
    this.heartbeat = setInterval(() => {
      this.subscription?.perform("announce", { event: "here" })
      this.expirePeers()
    }, 3000)
  }

  onChannelMessage(data) {
    if (data.user && data.user.id === this.userIdValue) return // soi-même
    switch (data.kind) {
      case "presence": this.onPresence(data); break
      case "cursor": this.onPeerCursor(data); break
      case "mutation": this.refreshLayers(); break
      case "restored":
        this.showToast(this.restoredToastValue.replace("%{name}", data.name).replace("%{by}", data.by))
        this.refreshLayers()
        break
    }
  }

  onPresence(data) {
    if (data.event === "leave") {
      this.peers.delete(data.user.id)
      this.removePeerCursor(data.user.id)
    } else {
      this.peers.set(data.user.id, { name: data.user.name, seen: Date.now() })
    }
    this.paintPresence()
  }

  expirePeers() {
    const now = Date.now()
    let changed = false
    this.peers.forEach((peer, id) => {
      if (now - peer.seen > 10000) { this.peers.delete(id); this.removePeerCursor(id); changed = true }
    })
    if (changed) this.paintPresence()
  }

  paintPresence() {
    if (!this.hasPresenceBarTarget) return
    this.presenceBarTarget.innerHTML = [...this.peers.entries()].map(([id, peer]) =>
      `<span class="flex h-6 w-6 items-center justify-center rounded-full text-glyph font-bold text-white ring-2 ring-white" style="background-color:${this.colorFor(id)}" title="${peer.name} — en ligne" data-presence-user="${id}">${(peer.name[0] || "?").toUpperCase()}</span>`
    ).join("")
  }

  cursorMove(e) {
    if (!this.subscription) return
    const now = Date.now()
    if (this.lastCursorAt && now - this.lastCursorAt < 90) return
    this.lastCursorAt = now
    const p = this.worldPoint(e)
    this.subscription.perform("cursor", { x: p.x / this.W, y: p.y / this.H })
  }

  onPeerCursor(data) {
    let layer = this.worldTarget.querySelector("[data-cursors]")
    if (!layer) {
      layer = document.createElementNS("http://www.w3.org/2000/svg", "g")
      layer.setAttribute("data-cursors", "")
      this.worldTarget.appendChild(layer)
    }
    const id = `peer-cursor-${data.user.id}`
    let g = layer.querySelector(`[id="${id}"]`)
    if (!g) {
      g = document.createElementNS("http://www.w3.org/2000/svg", "g")
      g.setAttribute("id", id)
      g.setAttribute("data-cursor-user", data.user.id)
      g.setAttribute("pointer-events", "none")
      const color = this.colorFor(data.user.id)
      g.innerHTML = `<path d="M0,0 L0,14 L4,10.5 L7,17 L9.5,16 L6.5,9.5 L11,9 Z" fill="${color}" stroke="#fff" stroke-width="1.2"></path>` +
        `<text x="13" y="16" font-size="11" font-weight="700" fill="${color}" stroke="#fff" stroke-width="3" paint-order="stroke" font-family="Lato, sans-serif">${data.user.name}</text>`
      layer.appendChild(g)
    }
    g.setAttribute("transform", `translate(${data.x * this.W} ${data.y * this.H})`)
    clearTimeout(this.cursorTimers?.[data.user.id])
    this.cursorTimers ||= {}
    this.cursorTimers[data.user.id] = setTimeout(() => g.remove(), 5000)
  }

  removePeerCursor(userId) {
    this.worldTarget.querySelector(`[data-cursor-user="${CSS.escape(String(userId))}"]`)?.remove()
  }

  // Rafraîchit les CALQUES depuis le serveur — la caméra et les targets
  // restent : seuls les groupes de contenu sont remplacés.
  //
  // #1384 (ISC-1481/1482) — C'EST AUSSI LE CHEMIN DES CRÉATIONS DE L'ÉDITEUR.
  // Poser un plant, fermer un tracé, poser un élément ou un commentaire ne
  // rechargent plus la page (`submitCanvasForm`) : ils écrivent en JSON puis
  // passent ici. Ce rafraîchissement doit donc laisser le plan EXACTEMENT où il
  // était — caméra, mais aussi ce que la caméra montre : la variante fine du
  // fond et ses tuiles déjà chargées (sans quoi un plan zoomé repasserait flou à
  // chaque plant posé), la sélection en cours et ses poignées, le fond atténué
  // d'un calage de pose. Et il remet à jour ce que le geste a changé hors de la
  // scène : les compteurs du rail palette, le bouton Commentaires.
  //
  // Rend une promesse : le geste qui vient d'écrire l'attend avant d'ouvrir le
  // panneau de l'objet créé, qui doit exister dans la scène à ce moment-là.
  async refreshLayers() {
    // ISC-608 — jamais pendant un trait : remplacer le SVG détruirait le geste
    // sous la main. On diffère à la fin du trait (onPointerUp). #1384 — ni
    // pendant le glisser d'un sommet ou d'un plant : le nœud tenu disparaîtrait.
    if (this.sketchDrawing || this.erasing || this.dragVertex || this.dragMarker) { this.pendingRefresh = true; return }
    // #751 — jamais tant qu'un calque né hors ligne attend sa synchro : le
    // serveur ne le connaît pas encore, et remplacer le SVG l'effacerait avec
    // ses traits. Le rejeu rappellera `refreshLayers` une fois la file vide.
    if (this.hasLocalSketchLayers()) return
    try {
      const response = await fetch(window.location.href, { headers: { "Accept": "text/html" } })
      if (!response.ok) return
      const doc = new DOMParser().parseFromString(await response.text(), "text/html")
      const freshSvg = doc.querySelector("svg[data-action]")
      if (!freshSvg) return
      // Un geste a pu commencer pendant l'aller-retour : on ne lui retire pas
      // le nœud sous la main, on repasse après lui.
      if (this.sketchDrawing || this.erasing || this.dragVertex || this.dragMarker) { this.pendingRefresh = true; return }
      // Le panneau Croquis (liste des calques) suit le même rafraîchissement :
      // un calque créé par un collaborateur — ou par soi via fetch — y apparaît.
      const freshPanel = doc.querySelector("[data-sketch-panel]")
      const panel = this.element.querySelector("[data-sketch-panel]")
      if (freshPanel && panel) panel.innerHTML = freshPanel.innerHTML
      // Le SVG ENTIER est remplacé via un tampon HTML (le parser HTML natif
      // pose les bons namespaces — innerHTML sur un SVGElement re-parse en
      // XML strict et vide le groupe). Les targets Stimulus sont des getters
      // dynamiques : ils retrouvent le nouveau nœud ; on ré-applique caméra
      // et sélection.
      const holder = document.createElement("div")
      holder.innerHTML = freshSvg.outerHTML
      const replacement = holder.querySelector("svg")
      if (!replacement) return
      const selectedPatchId = this.selectedEl?.dataset?.patchId || null
      const haloFeatureId = this.element.querySelector(".cn-feature-selected")?.dataset?.featureId || null
      this.carryBackgroundOver(replacement)
      this.selectedEl = null
      this.vertices = null
      this.svgTarget.replaceWith(replacement)
      this.applyCam()
      this.renderSketchLayers()
      this.paintSketchPanel()
      this.refreshRailCounts(doc)
      this.refreshLiveFragments(doc)
      this.restoreSelection(selectedPatchId, haloFeatureId)
      // Le calage de pose en cours (ISC-1490) survit au rafraîchissement : le
      // fond neuf reprend la pose qu'on est en train d'écrire et son voile.
      if (this.posePanelOpen() && this.poseRow && this.hasBackgroundImageTarget) {
        const pose = poseOf(this.poseRow)
        applyPose(this.backgroundImageTarget, pose, this.poseRotation())
        if (this.hasTileLayerTarget) applyPose(this.tileLayerTarget, pose, this.poseRotation())
        this.dimBackgroundForPose(true)
      }
    } catch { /* hors ligne : la prochaine mutation retentera */ }
  }

  // Le fond que la scène neuve apporte est le MÊME que celui qu'on regarde
  // (même identifiant, même pyramide) : on lui transmet ce qui est déjà chargé
  // plutôt que de repartir de la variante allégée. Sans ça, sur un plan zoomé
  // au-delà de DETAIL_ZOOM, chaque plant posé faisait repasser le fond flou le
  // temps de retélécharger — c'est-à-dire 87 fois pour 87 plants.
  carryBackgroundOver(replacement) {
    const oldImage = this.hasBackgroundImageTarget ? this.backgroundImageTarget : null
    const newImage = replacement.querySelector('[data-concept-canvas-target="backgroundImage"]')
    if (!oldImage || !newImage || oldImage.dataset.backgroundId !== newImage.dataset.backgroundId) {
      this.detailState = null
      return
    }
    newImage.setAttribute("href", oldImage.getAttribute("href"))
    const oldLayer = this.hasTileLayerTarget ? this.tileLayerTarget : null
    const newLayer = replacement.querySelector('[data-concept-canvas-target="tileLayer"]')
    if (oldLayer && newLayer && oldLayer.dataset.tileUrl === newLayer.dataset.tileUrl) {
      // Les tuiles DÉMÉNAGENT (nœuds déplacés, pas copiés) : la table
      // `this.tiles` reste juste, et `updateTiles` ne recharge rien.
      newLayer.replaceChildren(...oldLayer.childNodes)
      this.tileLayerEl = newLayer
    }
  }

  // #1384 — la sélection d'avant le rafraîchissement, reposée sur la scène
  // neuve : le patch reprend son contour et ses poignées, l'élément son halo, le
  // rail sa cible. Un objet disparu entre-temps (retiré par un collaborateur)
  // ne se repose pas, et le rail se désarme. Le panneau, lui, n'a pas bougé :
  // il vit hors du SVG.
  restoreSelection(patchId, featureId) {
    const g = patchId ? this.worldTarget.querySelector(`[data-patch-id="${CSS.escape(patchId)}"]`) : null
    if (g) this.highlightPatch(g)
    this.syncRail(g ? patchId : null)
    const feature = featureId ? this.worldTarget.querySelector(`[data-feature-id="${CSS.escape(featureId)}"]`) : null
    feature?.classList.add("cn-feature-selected")
  }

  // #1384 (ISC-1481) — LE RAIL DIT CE QUI VIENT D'ÊTRE POSÉ. Poser un plant
  // rechargeait la page, et les compteurs « posé / prévu » suivaient d'eux-mêmes.
  // Sans rechargement, seules les lignes dont le COMPTE a changé sont remplacées
  // (par leur `id` stable, `rail-item-<id>`) : une ligne qu'on est en train de
  // glisser ne disparaît pas sous le pointeur, et les filtres de session
  // (recherche, « À placer ») se rejouent sur les lignes neuves.
  refreshRailCounts(doc) {
    const total = this.element.querySelector("#rail-total")
    const freshTotal = doc.querySelector("#rail-total")
    if (total && freshTotal && total.outerHTML !== freshTotal.outerHTML) total.replaceWith(document.importNode(freshTotal, true))
    doc.querySelectorAll("[data-rail-row][id]").forEach((freshRow) => {
      const row = this.element.querySelector(`#${CSS.escape(freshRow.id)}`)
      if (!row) return
      const compte = (el) => el.querySelector("[data-testid^='rail-count-']")?.outerHTML
      if (row.dataset.railState === freshRow.dataset.railState && compte(row) === compte(freshRow)) return
      row.replaceWith(document.importNode(freshRow, true))
    })
    this.applyRailFilters()
  }

  // Les éléments hors scène qui portent un ÉTAT de la scène — le compte des
  // commentaires ouverts, celui des croquis — se déclarent `data-canvas-live`.
  // On en reprend le contenu et le nom accessible, jamais le nœud : un style
  // posé en ligne (le mode offline masque le bouton Commentaires) reste posé.
  refreshLiveFragments(doc) {
    this.element.querySelectorAll("[data-canvas-live]").forEach((el) => {
      const fresh = doc.querySelector(`[data-canvas-live="${CSS.escape(el.dataset.canvasLive)}"]`)
      if (!fresh) return
      if (el.innerHTML !== fresh.innerHTML) el.innerHTML = fresh.innerHTML
      ;["aria-label", "title"].forEach((attr) => {
        if (fresh.hasAttribute(attr)) el.setAttribute(attr, fresh.getAttribute(attr))
      })
    })
  }

  // Un seul toast client, deux appelants (mutations live, refus au lecteur).
  // Les deux copies divergeaient déjà par leur durée ; elles se posaient toutes
  // deux à `bottom-6`, sur la bande basse du canvas — au-dessus des commandes
  // que leurs messages désignent. Elles montent avec le toast serveur.
  //
  // #1384 — et un troisième : la confirmation d'une création faite sans
  // rechargement (`submitCanvasForm`), qui reprend le `editor-toast` du flash
  // serveur qu'elle remplace. `alerte` le teint comme le flash d'un refus.
  toast(message, { testid, ms, alerte = false }) {
    document.querySelectorAll(`[data-testid="${testid}"]`).forEach((ancien) => ancien.remove())
    const el = document.createElement("div")
    el.dataset.testid = testid
    el.className = alerte
      ? "fixed bottom-24 left-1/2 z-50 max-w-[min(32rem,calc(100vw-2rem))] -translate-x-1/2 rounded-xl bg-red-700 px-4 py-2.5 text-sm font-medium text-white shadow-xl"
      : "fixed bottom-24 left-1/2 z-50 max-w-[min(32rem,calc(100vw-2rem))] -translate-x-1/2 rounded-xl bg-loam-900 px-4 py-2.5 text-sm font-medium text-white shadow-xl"
    el.textContent = message
    // Ancré dans l'éditeur, pas dans <body> : en plein écran navigateur, un
    // nœud hors de l'élément fullscreen ne se rend pas — le toast disparaîtrait.
    this.element.appendChild(el)
    setTimeout(() => el.remove(), ms)
  }

  showToast(message) {
    this.toast(message, { testid: "live-toast", ms: 5000 })
  }

  // ── Outils ────────────────────────────────────────────────────────────
  READER_BLOCKED_TOOLS = ["patch", "water", "access", "structure", "animal", "scale", "draw"]

  setTool(event, name) {
    const next = name || event.currentTarget.dataset.tool
    if (this.readerValue && this.READER_BLOCKED_TOOLS.includes(next)) {
      this.showReaderToast()
      return
    }
    this.tool = next
    this.cancelDraft()
    if (this.tool !== "scale" && this.scalePoints?.length) {
      this.scalePoints = []
      this.scalePanelTarget.classList.add("hidden")
      this.scalePanelTarget.classList.remove("flex")
    }
    this.paintToolbar()
  }

  paintToolbar() {
    this.toolButtonTargets.forEach((b) => {
      const active = b.dataset.tool === this.tool
      b.classList.toggle("bg-brand-600", active)
      b.classList.toggle("text-white", active)
      b.classList.toggle("text-loam-500", !active)
    })
    // ISC-603 — la barre du crayon (mode, couleur, taille, annuler) n'existe
    // que l'outil en main ; le croquis redevient traversable dès qu'on le quitte.
    if (this.hasSketchBarTarget) {
      this.sketchBarTarget.classList.toggle("hidden", this.tool !== "draw")
      this.sketchBarTarget.classList.toggle("flex", this.tool === "draw")
      if (this.tool === "draw") this.paintSketchBar()
    }
    const helps = { patch: this.helpPatchValue, water: this.helpWaterValue, access: this.helpAccessValue, scale: this.helpScaleValue, comment: this.helpCommentValue }
    if (helps[this.tool]) {
      this.helpTextTarget.textContent = helps[this.tool]
      this.helpTarget.classList.remove("hidden")
      this.helpTarget.classList.add("flex")
    } else {
      this.helpTarget.classList.add("hidden")
      this.helpTarget.classList.remove("flex")
    }
  }

  // ── Calques WASPA (ISC-1210/1211) ─────────────────────────────────────
  //
  // CE SONT EUX QUE MICHAEL A VUS SE REMETTRE À ZÉRO (2026-09-10) : « quand la
  // page est rechargée, la visibilité des calques se remet par défaut ». Et pour
  // cause — ces deux gestes posaient un `style.display` / `style.pointerEvents`
  // dans le DOM et repartaient. Rien n'était rangé nulle part : ni serveur, ni
  // même localStorage (les calques WalOnMap, eux, avaient au moins ça). Le
  // premier aller-retour serveur — poser un élément, changer d'onglet, recharger
  // — emportait tout.
  //
  // Ils écrivent désormais dans la préférence de l'UTILISATEUR, par le même
  // magasin que les calques WalOnMap et les croquis. Et le HTML arrive déjà
  // peint (`waspa_layer_style`, ISC-1214) : rien ne se rejoue au montage.
  toggleLayer(event) {
    const key = event.currentTarget.dataset.layer
    const g = this.worldTarget.querySelector(`[data-layer="${key}"]`)
    if (!g) return
    const hidden = g.style.display === "none"
    g.style.display = hidden ? "" : "none"
    event.currentTarget.classList.toggle("text-loam-300", !hidden)
    event.currentTarget.classList.toggle("text-brand-600", hidden)
    this.prefs?.merge({ waspa: { [key]: { hidden: !hidden } } })
  }

  toggleLock(event) {
    const key = event.currentTarget.dataset.layer
    const g = this.worldTarget.querySelector(`[data-layer="${key}"]`)
    if (!g) return
    const locked = g.style.pointerEvents === "none"
    g.style.pointerEvents = locked ? "" : "none"
    event.currentTarget.classList.toggle("text-amber-600", !locked)
    event.currentTarget.classList.toggle("text-loam-300", locked)
    if (!locked && this.selectedEl?.closest(`[data-layer="${key}"]`)) this.deselect()
    this.prefs?.merge({ waspa: { [key]: { locked: !locked } } })
  }

  // ── #1322 : LE RAIL GAUCHE SE REPLIE ──────────────────────────────────
  //
  // Michael, 2026-09-19 : « la colonne à gauche […] doit pouvoir être masquée
  // […] pour que l'écran soit disponible dans toute sa largeur pour l'outil de
  // plan ». Sur un portable 13″, 240 px de rail plus le panneau de sélection
  // laissaient au plan la moitié de l'écran.
  //
  // CE QUI N'EST PAS ÉCRIT ICI, ET C'EST VOLONTAIRE : aucun recalcul de caméra.
  // Le SVG porte un `viewBox` FIXE (0 0 1600 900) en `xMidYMid meet` — la scène
  // est en coordonnées monde et c'est le navigateur qui la remet à l'échelle du
  // cadre. Élargir le cadre ne change donc ni `cam.x/y/s` ni le `viewBox` : un
  // « recalage » maison ne ferait que déplacer ce que le SVG tient déjà juste.
  // Ce qui dépend VRAIMENT de la largeur en pixels, c'est la résolution des
  // tuiles (`scheduleTiles`) et le seuil de bascule du fond détaillé — d'où
  // `applyCam()`, le chemin existant, appelé tel quel plutôt qu'un second.
  toggleRail() {
    this.paintRail(!this.railCollapsed)
    this.prefs?.merge({ ui: { rail: this.railCollapsed ? "collapsed" : "open" } })
    this.applyCam()
  }

  // L'état servi par le serveur fait foi. Hors ligne, le HTML peut sortir du
  // cache du service worker (#751) et ignorer une bascule faite depuis : là, et
  // là seulement, le miroir local en sait plus que la page — même règle que
  // `loadSketchPrefs`, à laquelle ceci ne fait qu'ajouter une famille.
  loadRailPref() {
    const servi = (this.layerPrefsValue || {}).ui || {}
    const stored = navigator.onLine === false
      ? { ...servi, ...((this.prefs?.mirror() || {}).ui || {}) }
      : servi
    this.paintRail(stored.rail === "collapsed")
    this.paintWaspaLayers(stored.layers === "collapsed")
  }

  // ── #1384 (ISC-1483) : LA LISTE DES CALQUES SE REPLIE SEULE ────────────
  //
  // Retour d'usage de Michael, 2026-09-26, en plaçant les 87 plants de
  // « Jardins d'ici » : la liste des calques tenait le haut du rail et la
  // palette défilait dans ce qu'il restait. Le repli du rail entier (#1322)
  // n'y répondait pas — il emporte la palette avec lui. Ce repli-ci est
  // indépendant de celui-là, et se range au même endroit (`ui.layers`).
  // Aucune hauteur n'est calculée ici : la palette est `flex-1`, elle prend
  // d'elle-même ce que la liste lui rend.
  toggleWaspaLayers() {
    this.paintWaspaLayers(!this.waspaLayersCollapsed)
    this.prefs?.merge({ ui: { layers: this.waspaLayersCollapsed ? "collapsed" : "open" } })
  }

  paintWaspaLayers(collapsed) {
    this.waspaLayersCollapsed = collapsed
    if (this.hasWaspaLayerListTarget) {
      const classes = this.waspaLayerListTarget.dataset[collapsed ? "classCollapsed" : "classOpen"]
      if (classes) this.waspaLayerListTarget.className = classes
    }
    const bouton = this.element.querySelector("[data-testid=waspa-layers-toggle]")
    if (!bouton) return
    const label = bouton.dataset[collapsed ? "labelCollapsed" : "labelOpen"]
    bouton.setAttribute("aria-expanded", String(!collapsed))
    if (label) {
      bouton.setAttribute("aria-label", label)
      bouton.setAttribute("title", label)
    }
  }

  // Les deux chaînes de classes viennent du serveur (`ConceptioHelper`) et sont
  // posées telles quelles : le client ne compose aucune classe Tailwind, sans
  // quoi le scanner n'en produirait pas la feuille de style.
  paintRail(collapsed) {
    this.railCollapsed = collapsed
    const etat = collapsed ? "classCollapsed" : "classOpen"
    if (this.hasRailTarget && this.railTarget.dataset[etat]) this.railTarget.className = this.railTarget.dataset[etat]
    if (this.hasRailHandleTarget && this.railHandleTarget.dataset[etat]) {
      this.railHandleTarget.className = this.railHandleTarget.dataset[etat]
    }
    // `aria-expanded` appartient aux BOUTONS qui commandent le rail, pas à
    // l'aside qu'ils commandent : les deux le portent, et les deux le suivent.
    this.element.querySelectorAll("[data-testid=rail-collapse], [data-testid=rail-expand]")
      .forEach((bouton) => bouton.setAttribute("aria-expanded", String(!collapsed)))
  }

  // ── Conversions ───────────────────────────────────────────────────────
  viewPoint(e) {
    const pt = this.svgTarget.createSVGPoint()
    pt.x = e.clientX
    pt.y = e.clientY
    return pt.matrixTransform(this.svgTarget.getScreenCTM().inverse())
  }

  worldPoint(e) {
    const pt = this.svgTarget.createSVGPoint()
    pt.x = e.clientX
    pt.y = e.clientY
    return pt.matrixTransform(this.worldTarget.getScreenCTM().inverse())
  }

  normalized(p) {
    return [
      Math.min(Math.max(p.x / this.W, 0), 1),
      Math.min(Math.max(p.y / this.H, 0), 1)
    ]
  }

  // ── Caméra ────────────────────────────────────────────────────────────
  applyCam() {
    this.worldTarget.setAttribute("transform", `translate(${this.cam.x} ${this.cam.y}) scale(${this.cam.s})`)
    this.maybeLoadDetail()
    this.scheduleTiles()
  }

  // Le fond arrive en version allégée — une ortho de drone fait des centaines
  // de mégapixels, et le navigateur les décode TOUS. Au-delà du seuil de zoom,
  // le détail vaut son téléchargement : on le précharge hors écran et on ne
  // substitue qu'une fois prêt, sinon la scène clignoterait en plein travail.
  // Une seule tentative : un échec réseau laisse la version légère en place
  // plutôt que de relancer à chaque cran de molette.
  DETAIL_ZOOM = 3

  maybeLoadDetail() {
    if (this.detailState || !this.hasBackgroundImageTarget) return
    const src = this.backgroundImageTarget.dataset.detailSrc
    if (!src || this.cam.s < this.DETAIL_ZOOM) return

    this.detailState = "loading"
    const preload = new Image()
    preload.onload = () => {
      this.backgroundImageTarget.setAttribute("href", src)
      this.detailState = "loaded"
    }
    preload.onerror = () => { this.detailState = "failed" }
    preload.src = src
  }

  // ── #1325 (ISC-1374) : CHACUN REGARDE LE FOND QU'IL VEUT ──────────────
  //
  // Michael, 2026-09-19 : « pouvoir choisir mon fond en fonction de ce que je
  // suis en train de faire ». La bascule ne recharge RIEN : la caméra est en
  // monde 1600×900, la sélection, les croquis et le panneau ouvert restent — on
  // remplace la source de l'`<image>` et, s'il y en a une, la couche de tuiles.
  // Le choix se range côté serveur par le magasin de préférences partagé.
  chooseBackground(event) {
    const row = event.currentTarget.closest("[data-background-row]")
    if (row) this.showBackground(row)
  }

  // ⇧B — faire défiler les fonds sans quitter le clavier.
  cycleBackground() {
    const rows = this.backgroundRows()
    if (rows.length < 2) return
    const current = rows.indexOf(this.activeBackgroundRow())
    this.showBackground(rows[(current + 1) % rows.length])
  }

  backgroundRows() { return [ ...this.element.querySelectorAll("[data-background-row]") ] }

  activeBackgroundRow() {
    const id = this.hasBackgroundImageTarget ? this.backgroundImageTarget.dataset.backgroundId : null
    return this.backgroundRows().find((row) => row.dataset.backgroundId === id) || this.backgroundRows()[0] || null
  }

  showBackground(row) {
    if (!row || !this.hasBackgroundImageTarget || !row.dataset.displaySrc) return

    this.backgroundRows().forEach((other) => {
      const radio = other.querySelector('input[type="radio"]')
      if (radio) radio.checked = other === row
      other.classList.toggle("bg-loam-50", other === row)
    })

    const image = this.backgroundImageTarget
    image.dataset.backgroundId = row.dataset.backgroundId
    image.setAttribute("href", row.dataset.displaySrc)
    // La variante fine appartient au fond qu'on vient de poser : on remet le
    // cran de détail à zéro, sinon le prochain zoom servirait celle d'avant.
    if (row.dataset.detailSrc) image.dataset.detailSrc = row.dataset.detailSrc
    else delete image.dataset.detailSrc
    this.detailState = null

    const pose = poseOf(row)
    const degrees = Number(row.dataset.rotationDegrees) || 0
    applyPose(image, pose, degrees)
    this.swapTileLayer(row, pose, degrees)
    this.paintNorthNeedle(degrees)

    this.prefs?.merge({ backgrounds: { active: Number(row.dataset.backgroundId) } })
    this.refreshPosePanel()
    this.scheduleTiles()
  }

  paintNorthNeedle(degrees) {
    const needle = this.element.querySelector('[data-concept-canvas-target="northNeedle"]')
    if (needle) needle.style.transform = `rotate(${degrees}deg)`
  }

  // La couche de tuiles suit le fond : elle apparaît, change de pyramide ou
  // disparaît selon ce que porte le fond choisi. On repart toujours d'un groupe
  // VIDE — une tuile du fond précédent n'a rien à faire sur celui-ci.
  swapTileLayer(row, pose, degrees) {
    let layer = this.element.querySelector('[data-concept-canvas-target="tileLayer"]')
    this.tiles = new Map()
    this.tileFailures = new Set()

    if (row.dataset.tiled !== "1") {
      layer?.remove()
      this.tileLayerEl = null
      return
    }

    if (!layer) {
      layer = document.createElementNS("http://www.w3.org/2000/svg", "g")
      layer.dataset.conceptCanvasTarget = "tileLayer"
      layer.dataset.testid = "tile-layer"
      const clip = this.element.querySelector("clipPath[id^='cn-tiles-clip-']")
      if (clip) layer.setAttribute("clip-path", `url(#${clip.id})`)
      this.backgroundImageTarget.after(layer)
    }
    layer.innerHTML = ""
    layer.dataset.levels = row.dataset.levels
    layer.dataset.imageWidth = row.dataset.imageWidth
    layer.dataset.imageHeight = row.dataset.imageHeight
    layer.dataset.tileSize = row.dataset.tileSize
    layer.dataset.tileUrl = row.dataset.tileUrl
    applyPose(layer, pose, degrees)
    this.tileLayerEl = layer
  }

  // ── #1325 (ISC-1375) : LA POSE ────────────────────────────────────────
  //
  // Deux clichés de drone n'ont jamais le même cadrage : sans pose propre, les
  // plants posés sur le premier tomberaient à côté sur le second. On ajuste donc
  // le FOND, jamais la scène — ni les patches, ni les croquis, ni les épingles
  // ne bougent d'un pixel pendant ce geste.
  POSE_SAVE_DELAY = 400

  openPosePanel(event) {
    const id = event.currentTarget.dataset.backgroundId
    const row = this.backgroundRows().find((r) => r.dataset.backgroundId === id)
    if (!row || !this.hasPosePanelTarget) return

    // On pose ce qu'on VOIT : basculer d'abord, sinon le fond bougerait hors
    // de l'écran et le geste se ferait à l'aveugle.
    if (this.activeBackgroundRow() !== row) this.showBackground(row)
    this.poseRow = row
    event.currentTarget.closest("details")?.removeAttribute("open")
    // #1384 (ISC-1488) — le menu vit désormais DANS le tiroir « Paramètres de
    // la vue » : on le referme aussi, pour que le plan soit dégagé au moment
    // de caler. Le panneau de pose, lui, reste jusqu'à sa croix (ISC-1490).
    event.currentTarget.closest(`details:has(${this.PANNEAUX})`)?.removeAttribute("open")

    this.posePanelTarget.classList.remove("hidden")
    this.posePanelTarget.classList.add("flex")
    this.dimBackgroundForPose(true)
    this.refreshPosePanel()
  }

  closePosePanel() {
    if (!this.hasPosePanelTarget) return
    this.posePanelTarget.classList.add("hidden")
    this.posePanelTarget.classList.remove("flex")
    this.dimBackgroundForPose(false)
    this.poseRow = null
  }

  // Pendant l'ajustement, le fond passe à 50 % : ce qui est DESSOUS (l'ortho
  // WalOnMap, les tracés) sert de repère, et c'est contre ce repère qu'on cale.
  dimBackgroundForPose(on) {
    const value = on ? "0.5" : ""
    if (this.hasBackgroundImageTarget) this.backgroundImageTarget.style.opacity = value
    const layer = this.element.querySelector('[data-concept-canvas-target="tileLayer"]')
    if (layer) layer.style.opacity = value
  }

  posePanelOpen() { return this.hasPosePanelTarget && !this.posePanelTarget.classList.contains("hidden") }

  nudgePoseScale(event) {
    const pose = poseOf(this.poseRow)
    const factor = 1 + Number(event.currentTarget.dataset.step) / 100
    this.writePose({ ...pose, scale: pose.scale * factor })
  }

  // Les mètres passent par l'étendue de la scène — un mètre saisi est un mètre
  // au sol, comme `rescale_by!` et `nudge_anchor!`. Scène non calée : le pas
  // vaut alors 1 % de la scène, faute de mieux — on ne fabrique pas de mètres.
  nudgePoseOffset(event) {
    const pose = poseOf(this.poseRow)
    const metresX = Number(event.currentTarget.dataset.dx) || 0
    const metresY = Number(event.currentTarget.dataset.dy) || 0
    const widthM = Number(this.posePanelTarget.dataset.widthM) || 0
    const heightM = Number(this.posePanelTarget.dataset.heightM) || 0
    this.writePose({
      ...pose,
      dx: pose.dx + (widthM > 0 ? metresX / widthM : metresX * 0.01),
      dy: pose.dy + (heightM > 0 ? metresY / heightM : metresY * 0.01)
    })
  }

  nudgePoseRotation(event) {
    const degrees = this.poseRotation() + Number(event.currentTarget.dataset.step)
    this.writePose(poseOf(this.poseRow), degrees)
  }

  resetPose() { this.writePose({ scale: 1, dx: 0, dy: 0 }, 0) }

  applySuggestedPose() {
    const raw = this.poseRow?.dataset.suggestedPose
    if (!raw) return
    try {
      const s = JSON.parse(raw)
      this.writePose({ scale: Number(s.scale) || 1, dx: Number(s.dx) || 0, dy: Number(s.dy) || 0 },
                     Number(s.rotation) || 0)
    } catch { /* suggestion illisible : on ne touche à rien */ }
  }

  poseRotation() {
    return Number(this.poseRow?.dataset.rotationDegrees) || 0
  }

  // Un seul point d'écriture : on repeint immédiatement (le geste est visuel,
  // il ne peut pas attendre un aller-retour) et on range après le silence.
  writePose(pose, degrees = null) {
    if (!this.poseRow) return
    const angle = degrees === null ? this.poseRotation() : ((degrees % 360) + 360) % 360
    const clean = {
      scale: Math.min(Math.max(pose.scale, 0.05), 20),
      dx: Math.min(Math.max(pose.dx, -2), 2),
      dy: Math.min(Math.max(pose.dy, -2), 2)
    }
    applyPose(this.poseRow, clean, angle)
    applyPose(this.hasBackgroundImageTarget ? this.backgroundImageTarget : null, clean, angle)
    const layer = this.element.querySelector('[data-concept-canvas-target="tileLayer"]')
    if (layer) applyPose(layer, clean, angle)
    this.paintNorthNeedle(angle)
    this.refreshPosePanel()
    this.scheduleTiles()

    clearTimeout(this.poseTimer)
    const url = this.poseRow.dataset.updateUrl
    this.poseTimer = setTimeout(() => {
      fetch(url, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
        },
        body: JSON.stringify({ pose: { ...clean, rotation: angle } })
      }).catch(() => { /* hors ligne : la pose reste à l'écran, le geste se refait */ })
    }, this.POSE_SAVE_DELAY)
  }

  refreshPosePanel() {
    if (!this.posePanelOpen()) return
    this.poseRow ||= this.activeBackgroundRow()
    if (!this.poseRow) return
    const pose = poseOf(this.poseRow)
    if (this.hasPoseNameTarget) this.poseNameTarget.textContent = this.poseRow.dataset.backgroundName || ""
    if (this.hasPoseScaleLabelTarget) this.poseScaleLabelTarget.textContent = `${Math.round(pose.scale * 1000) / 10} %`
    if (this.hasPoseOffsetLabelTarget) {
      const widthM = Number(this.posePanelTarget.dataset.widthM) || 0
      const heightM = Number(this.posePanelTarget.dataset.heightM) || 0
      this.poseOffsetLabelTarget.textContent = widthM > 0 && heightM > 0
        ? `${Math.round(pose.dx * widthM * 10) / 10} m · ${Math.round(pose.dy * heightM * 10) / 10} m`
        : `${Math.round(pose.dx * 1000) / 10} % · ${Math.round(pose.dy * 1000) / 10} %`
    }
    if (this.hasPoseRotationLabelTarget) this.poseRotationLabelTarget.textContent = `${this.poseRotation()}°`
    if (this.hasPoseSuggestionTarget) {
      const has = !!this.poseRow.dataset.suggestedPose
      this.poseSuggestionTarget.classList.toggle("hidden", !has)
      this.poseSuggestionTarget.classList.toggle("flex", has)
    }
  }

  // ── #709 : la pyramide de tuiles ──────────────────────────────────────
  // Une ortho de 15 ha ne tient dans AUCUNE variante : à 8192 px elle donne
  // 6 cm/pixel, et monter d'un cran demanderait 1 Go décodé au navigateur. La
  // pyramide renverse le problème — on ne charge que les tuiles visibles, au
  // niveau de détail que l'écran peut réellement montrer. Mémoire constante,
  // quel que soit le poids de l'ortho.
  //
  // Le `display` reste TOUJOURS rendu dessous : une tuile manquante, un réseau
  // coupé, une pyramide périmée dégradent vers l'affichage d'avant — jamais
  // vers un écran vide.
  TILE_MARGIN = 1     // une tuile de rab autour du champ visible
  MAX_TILES = 120     // plafond DUR du DOM : au-delà, on prend un niveau plus grossier
  TILE_DEBOUNCE = 150 // ms — on charge quand la caméra se pose, pas pendant le geste

  // Le pan et le zoom sont continus : sans ce délai, un seul geste tirerait
  // des rafales de tuiles aussitôt hors champ.
  scheduleTiles() {
    if (!this.hasTileLayerTarget) return
    clearTimeout(this.tileTimer)
    this.tileTimer = setTimeout(() => this.updateTiles(), this.TILE_DEBOUNCE)
  }

  // La géométrie du fond, relue du DOM à chaque fois : `refreshLayers()`
  // remplace le SVG entier, et l'orientation change en direct sous nos pieds.
  tileGeometry() {
    const layer = this.tileLayerTarget
    const W = Number(layer.dataset.imageWidth)
    const H = Number(layer.dataset.imageHeight)
    const T = Number(layer.dataset.tileSize)
    const levels = Number(layer.dataset.levels)
    if (!(W > 0 && H > 0 && T > 0 && levels > 0)) return null
    // CADRAGE — les tuiles et l'`<image>` de fond sont deux rendus du MÊME
    // document, l'un sur l'autre : elles doivent le poser au même endroit, à
    // la même échelle. `s` est le facteur unités-de-scène par pixel natif.
    //
    // Le 2026-09-02 le fond est passé de `slice` à `meet` (un plan 4:3
    // arrivait rogné) et cette ligne est restée en `slice`. Au-dessus de
    // DETAIL_ZOOM, les tuiles repeignaient donc le fond à une AUTRE échelle et
    // à une AUTRE position, pendant que les tracés ne bougeaient pas : ils
    // semblaient sauter à un cran de zoom précis, et se recalaient en
    // dézoomant sous le seuil. Mesuré en production le 2026-09-10 sur le
    // design 21 — ortho 8389×2994 dans une scène 16:9 : s = 0,3006 côté
    // tuiles contre 0,19073 côté image, 461 unités de scène d'écart.
    //
    // On ne recopie donc plus le choix de cadrage : on le LIT sur l'image. Les
    // deux ne peuvent plus diverger, quoi qu'on change dans la vue.
    const s = this.backgroundSliceFit()
      ? Math.max(this.W / W, this.H / H)
      : Math.min(this.W / W, this.H / H)
    return {
      layer, W, H, T, levels, s,
      ox: (this.W - W * s) / 2,
      oy: (this.H - H * s) / 2,
      rotation: Number(layer.dataset.rotationDegrees) || 0,
      // #1325 — la POSE du fond. Le groupe de tuiles la porte comme l'`<image>` :
      // sans elle, le champ visible serait calculé dans le repère de la scène
      // alors que les tuiles vivent dans celui du fond posé — exactement le
      // défaut du 2026-09-10, à une transformation près.
      pose: poseOf(layer),
      urlTemplate: layer.dataset.tileUrl
    }
  }

  // `slice` COUVRE la scène et rogne le débord ; `meet` (le cadrage en vigueur)
  // contient l'image entière et laisse du vide autour. Sans image de fond il
  // n'y a pas de tuiles — la valeur par défaut ne sert qu'à ne jamais lever.
  backgroundSliceFit() {
    if (!this.hasBackgroundImageTarget) return false
    return (this.backgroundImageTarget.getAttribute("preserveAspectRatio") || "").trim().endsWith("slice")
  }

  // Le champ visible, exprimé dans le repère LOCAL du groupe de tuiles —
  // c'est-à-dire avant sa rotation. Le groupe tourne de +deg autour de
  // (800, 450) ; on ramène donc les quatre coins du rectangle visible de
  // −deg, et on en prend la boîte englobante.
  visibleFieldFor(rotation, pose = { scale: 1, dx: 0, dy: 0 }) {
    const x0 = -this.cam.x / this.cam.s
    const y0 = -this.cam.y / this.cam.s
    const corners = [
      [x0, y0], [x0 + this.W / this.cam.s, y0],
      [x0, y0 + this.H / this.cam.s], [x0 + this.W / this.cam.s, y0 + this.H / this.cam.s]
    ]
    const rad = (-rotation * Math.PI) / 180
    const cos = Math.cos(rad)
    const sin = Math.sin(rad)
    const cx = this.W / 2
    const cy = this.H / 2
    // #1325 — on DÉFAIT la pose dans l'ordre inverse de celui où le `transform`
    // l'applique (translate ∘ rotate ∘ scale) : d'abord le décalage, puis la
    // rotation, puis l'échelle. À pose neutre, les deux ajouts sont des
    // identités et le calcul est celui d'avant, au chiffre près.
    const scale = pose.scale || 1
    const tx = pose.dx * WORLD_W
    const ty = pose.dy * WORLD_H
    const pts = corners.map(([x, y]) => {
      const dx = x - tx - cx
      const dy = y - ty - cy
      const rx = dx * cos - dy * sin
      const ry = dx * sin + dy * cos
      return [cx + rx / scale, cy + ry / scale]
    })
    const xs = pts.map((p) => p[0])
    const ys = pts.map((p) => p[1])
    return { minX: Math.min(...xs), maxX: Math.max(...xs), minY: Math.min(...ys), maxY: Math.max(...ys) }
  }

  // Le niveau où un pixel de tuile vaut environ un pixel d'écran. Dans une
  // pyramide vips, la page 0 est la pleine résolution et chaque page suivante
  // divise par deux — en arrondissant vers le BAS (vérifié contre libvips
  // 8.17 : 1731 → 865 → 432, pas 866 → 433).
  tileLevelFor(geo) {
    // #1325 — la pose met le fond à l'échelle : une unité LOCALE du groupe de
    // tuiles vaut `pose.scale` unités de scène, donc autant de pixels écran.
    const screenPxPerSceneUnit = this.cam.s * (geo.pose?.scale || 1) *
      (this.svgTarget.clientWidth / this.W) * (window.devicePixelRatio || 1)
    const nativePxPerSceneUnit = 1 / geo.s
    const ideal = Math.floor(Math.log2(nativePxPerSceneUnit / Math.max(screenPxPerSceneUnit, 0.001)))
    return Math.min(Math.max(ideal, 0), geo.levels - 1)
  }

  levelSize(value, level) { return Math.floor(value / 2 ** level) }

  // Les tuiles à afficher, du niveau le plus fin que le DOM puisse porter.
  // Le plafond n'est pas indicatif : sur un écran à forte densité, le niveau
  // idéal peut demander plus de 120 tuiles — on prend alors le niveau
  // au-dessus, qui en demande quatre fois moins. Le DOM reste borné PAR
  // CONSTRUCTION, quel que soit l'écran.
  wantedTiles(geo) {
    const field = this.visibleFieldFor(geo.rotation, geo.pose)
    for (let level = this.tileLevelFor(geo); level < geo.levels; level++) {
      const span = geo.T * 2 ** level // largeur d'une tuile, en pixels natifs
      const cols = Math.ceil(this.levelSize(geo.W, level) / geo.T)
      const rows = Math.ceil(this.levelSize(geo.H, level) / geo.T)
      const range = (min, max, count) => {
        const lo = Math.max(0, Math.floor((min - this.TILE_MARGIN * span * geo.s) / (span * geo.s)))
        const hi = Math.min(count - 1, Math.floor((max + this.TILE_MARGIN * span * geo.s) / (span * geo.s)))
        return [lo, hi]
      }
      const [txMin, txMax] = range(field.minX - geo.ox, field.maxX - geo.ox, cols)
      const [tyMin, tyMax] = range(field.minY - geo.oy, field.maxY - geo.oy, rows)
      if (txMax < txMin || tyMax < tyMin) return []
      if ((txMax - txMin + 1) * (tyMax - tyMin + 1) > this.MAX_TILES) continue

      const tiles = []
      for (let ty = tyMin; ty <= tyMax; ty++) {
        for (let tx = txMin; tx <= txMax; tx++) {
          const wPx = Math.min(geo.T, this.levelSize(geo.W, level) - tx * geo.T) * 2 ** level
          const hPx = Math.min(geo.T, this.levelSize(geo.H, level) - ty * geo.T) * 2 ** level
          if (wPx <= 0 || hPx <= 0) continue
          // Un recouvrement d'un pixel du niveau courant, à droite et en bas :
          // sans lui, l'arrondi sous-pixel du rasteriseur laisse des fils du
          // fond entre les tuiles.
          const bleed = 2 ** level
          tiles.push({
            key: `${level}/${tx}/${ty}`, level, tx, ty,
            x: geo.ox + tx * span * geo.s, y: geo.oy + ty * span * geo.s,
            width: (wPx + bleed) * geo.s, height: (hPx + bleed) * geo.s
          })
        }
      }
      return tiles
    }
    return []
  }

  updateTiles() {
    if (!this.hasTileLayerTarget) return
    const layer = this.tileLayerTarget
    // `refreshLayers()` remplace le SVG entier : le groupe n'est plus le même
    // nœud, et les tuiles du précédent sont parties avec. On repart de zéro.
    if (this.tileLayerEl !== layer) {
      this.tileLayerEl = layer
      this.tiles = new Map()
      this.tileFailures = new Set()
    }
    this.tiles ||= new Map()
    this.tileFailures ||= new Set()

    const geo = this.tileGeometry()
    // Sous le seuil, `display` porte seul l'affichage : aucune requête ne part
    // pour un détail que l'écran ne peut de toute façon pas montrer.
    const wanted = (!geo || this.cam.s < this.DETAIL_ZOOM) ? [] : this.wantedTiles(geo)
    const keep = new Set(wanted.map((t) => t.key))

    for (const [key, element] of this.tiles) {
      if (keep.has(key)) continue
      element.remove()
      this.tiles.delete(key)
    }

    for (const tile of wanted) {
      if (this.tiles.has(tile.key) || this.tileFailures.has(tile.key)) continue
      this.loadTile(geo, tile, keep)
    }
  }

  // Une tuile n'entre dans le DOM qu'une fois DÉCODÉE : insérer l'`<image>`
  // avant montrerait l'icône de vignette cassée par-dessus le fond. Un échec
  // réseau condamne la tuile (comme `detailState` pour la variante `detail`) —
  // pas de boucle de redemande à chaque cran de molette.
  loadTile(geo, tile, keep) {
    const url = geo.urlTemplate
      .replace("{level}", tile.level).replace("{tx}", tile.tx).replace("{ty}", tile.ty)
    this.tiles.set(tile.key, this.placeholderFor(tile))

    const preload = new Image()
    preload.onload = () => {
      // La caméra a pu repartir pendant le chargement : on n'insère pas une
      // tuile déjà hors champ.
      if (!this.tiles.has(tile.key)) return
      const element = document.createElementNS("http://www.w3.org/2000/svg", "image")
      element.setAttribute("href", url)
      element.setAttribute("x", tile.x)
      element.setAttribute("y", tile.y)
      element.setAttribute("width", tile.width)
      element.setAttribute("height", tile.height)
      element.setAttribute("preserveAspectRatio", "none")
      element.dataset.tileKey = tile.key
      this.tileLayerEl.appendChild(element)
      this.tiles.set(tile.key, element)
    }
    preload.onerror = () => {
      this.tiles.delete(tile.key)
      this.tileFailures.add(tile.key)
    }
    preload.src = url
  }

  // Le temps du chargement, la clé occupe la place avec un objet inerte : il
  // n'est pas dans le DOM, donc `element.remove()` est un non-événement s'il
  // faut l'oublier avant que l'image arrive.
  placeholderFor(tile) { return { remove() {}, dataset: { tileKey: tile.key } } }

  // Le plafond était à 6, posé quand un fond de plan était un croquis scanné.
  // Sur une orthomosaïque de 15 ha, 6 s'atteint alors qu'on cherche encore
  // l'arbre à placer : la limite tombait avant les pixels disponibles.
  MAX_ZOOM = 20

  // Avec des tuiles, la limite n'est plus la RAM mais la RÉSOLUTION : on
  // s'arrête là où un pixel d'écran vaut environ un pixel natif (marge ×1,5,
  // pour laisser voir le grain plutôt que de couper net). Jamais moins que les
  // 20 d'avant — un fond tuilé ne doit pas zoomer moins loin qu'un fond léger.
  maxZoom() {
    if (!this.hasTileLayerTarget) return this.MAX_ZOOM
    const geo = this.tileGeometry()
    if (!geo) return this.MAX_ZOOM
    const perSceneUnit = (this.svgTarget.clientWidth / this.W) * (window.devicePixelRatio || 1)
    if (!(perSceneUnit > 0)) return this.MAX_ZOOM
    return Math.max(this.MAX_ZOOM, 1.5 / (geo.s * perSceneUnit))
  }

  zoomAbout(px, py, factor) {
    const s2 = Math.min(this.maxZoom(), Math.max(0.4, this.cam.s * factor))
    this.cam = { x: px - (px - this.cam.x) * (s2 / this.cam.s), y: py - (py - this.cam.y) * (s2 / this.cam.s), s: s2 }
    this.applyCam()
  }

  onWheel(e) {
    e.preventDefault()
    const p = this.viewPoint(e)
    this.zoomAbout(p.x, p.y, e.deltaY < 0 ? 1.12 : 1 / 1.12)
  }

  zoomIn() { this.zoomAbout(this.W / 2, this.H / 2, 1.2) }
  zoomOut() { this.zoomAbout(this.W / 2, this.H / 2, 1 / 1.2) }
  fitView() { this.cam = { x: 0, y: 0, s: 1 }; this.applyCam() }

  // Cadre la caméra sur le patch sélectionné (ISC-493 — arriver depuis le
  // dashboard ou une alerte ouvre le patch zoomé, avec de l'air autour).
  zoomToSelected() {
    const polygon = this.selectedEl?.querySelector("polygon")
    if (!polygon) return
    const pts = polygon.getAttribute("points").split(" ").map((s) => s.split(",").map(Number))
    const xs = pts.map((p) => p[0])
    const ys = pts.map((p) => p[1])
    const bx = Math.min(...xs)
    const by = Math.min(...ys)
    const bw = Math.max(...xs) - bx || 1
    const bh = Math.max(...ys) - by || 1
    const s = Math.min(6, Math.max(0.4, 0.7 * Math.min(this.W / bw, this.H / bh)))
    this.cam = { x: this.W / 2 - s * (bx + bw / 2), y: this.H / 2 - s * (by + bh / 2), s }
    this.applyCam()
  }

  // ── Pointeur ──────────────────────────────────────────────────────────
  onPointerDown(e) {
    if (e.button !== 0) return
    const handle = e.target.closest?.("[data-vertex-index]")
    if (handle && this.tool === "select") {
      if (this.readerValue) { this.showReaderToast(); return }
      this.dragVertex = { idx: Number(handle.dataset.vertexIndex) }
      return
    }
    // T6 — drag d'un marqueur placé (outil Sélection).
    const marker = e.target.closest?.(".cn-placed-marker")
    if (marker && this.tool === "select") {
      if (this.readerValue) { this.showReaderToast(); return }
      this.dragMarker = { el: marker, url: marker.dataset.url }
      return
    }
    // #1193 (ISC-1224) — LE PLAN REPREND LA MAIN. Un clic sur le plan referme
    // les panneaux qui le recouvrent, exactement comme il lâche la sélection :
    // un panneau ouvert ne survit pas au geste suivant sur le plan. Sous l'outil
    // Sélection seulement — les autres outils sont des gestes MODAUX (poser les
    // 2 points d'une échelle, écrire un commentaire ancré) dont le panneau EST
    // l'étape en cours, et le refermer effacerait le geste qu'on est en train de
    // faire. Placé APRÈS les poignées et les marqueurs : déplacer un sommet du
    // patch sélectionné ne doit pas fermer le panneau de ce patch.
    if (this.tool === "select") this.dismissPanels()
    // ISC-603 — l'outil Crayon : le stylet et la souris DESSINENT, le doigt
    // PANNE — c'est le geste terrain tablette (mine en main, deux doigts pour
    // naviguer) sans changer d'outil.
    if (this.tool === "draw") {
      if (e.pointerType === "touch") { this.panning = { x: e.clientX, y: e.clientY, cam: { ...this.cam } }; return }
      if (this.sketch.mode === "eraser") { this.erasing = true; this.eraseAt(e); return }
      this.beginStroke(e)
      return
    }
    if (this.tool === "scale") { this.addScalePoint(this.worldPoint(e)); return }
    if (this.tool === "comment") { this.startAnnotation(this.worldPoint(e)); return }
    if (this.DRAFT_KINDS.includes(this.tool)) { this.addDraftPoint(this.worldPoint(e)); return }
    if (this.tool === "structure" || this.tool === "animal") { this.placeFeature(this.tool, this.worldPoint(e)); return }
    this.panning = { x: e.clientX, y: e.clientY, cam: { ...this.cam } }
  }

  onPointerMove(e) {
    if (this.sketchDrawing) { this.extendStroke(e); return }
    if (this.erasing) { this.eraseAt(e); return }
    if (this.dragVertex) { this.moveVertex(e); return }
    if (this.dragMarker) { this.moveMarker(e); return }
    if (this.panning) {
      const scale = this.viewScale()
      this.cam.x = this.panning.cam.x + (e.clientX - this.panning.x) * scale
      this.cam.y = this.panning.cam.y + (e.clientY - this.panning.y) * scale
      this.applyCam()
    }
  }

  onPointerUp() {
    if (this.sketchDrawing) this.finishStroke()
    if (this.erasing) this.erasing = false
    if (this.dragVertex) {
      this.dragVertex = null
      this.persistVertices()
    }
    if (this.dragMarker) {
      this.persistMarker(this.dragMarker)
      this.dragMarker = null
    }
    this.panning = null
    // ISC-608 — le refresh différé pendant le trait part maintenant.
    if (this.pendingRefresh && !this.sketchDrawing) {
      this.pendingRefresh = false
      this.refreshLayers()
    }
  }

  // Pixels écran → unités viewBox (pour que le pan suive le doigt quel que
  // soit le redimensionnement du SVG).
  viewScale() {
    const ctm = this.svgTarget.getScreenCTM()
    return ctm ? 1 / ctm.a : 1
  }

  onKey(e) {
    if (/^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName) || e.target.isContentEditable) return
    if ((e.metaKey || e.ctrlKey) && (e.key === "z" || e.key === "Z")) {
      if (this.tool === "draw") { e.preventDefault(); this.sketchUndoLast() }
      return
    }
    if (e.key === "Escape") {
      if (this.draftPoints.length) this.cancelDraft()
      // En immersion SANS plein écran navigateur (repli), Échap rend la mise
      // en page ; avec, c'est le navigateur qui sort et fullscreenchange suit.
      else if (this.immersive && !document.fullscreenElement) this.exitImmersive()
      // #1193 (ISC-1219) — puis les panneaux qui recouvrent le plan. La chaîne
      // existante ne bouge pas : le tracé en cours d'abord, la sortie
      // d'immersion ensuite ; la fermeture de panneau s'insère AVANT le
      // `deselect()` nu, qui reste le dernier recours quand il ne reste rien à
      // fermer. Le garde-fou du haut de `onKey` tient : Échap dans un champ de
      // note ne descend jamais jusqu'ici.
      else if (this.dismissPanels()) { /* au moins un panneau s'est fermé */ }
      else this.deselect()
    }
    else if (e.key === "Enter" && this.draftPoints.length) { e.preventDefault(); this.finishDraft() }
    // #1325 (ISC-1374) — ⇧B fait défiler les fonds. AVANT les raccourcis
    // d'outil : sans ce test, ⇧B tomberait dans aucune branche, mais l'ordre
    // rend la règle lisible — un raccourci modifié se lit avant les nus.
    else if (e.shiftKey && (e.key === "B" || e.key === "b")) { e.preventDefault(); this.cycleBackground() }
    else if (e.key === "v" || e.key === "V") this.setTool(null, "select")
    else if (e.key === "p" || e.key === "P") this.setTool(null, "patch")
    else if (e.key === "d" || e.key === "D") this.setTool(null, "draw")
    else if (e.key === "f" || e.key === "F") this.toggleImmersive()
    // #1322 — `[` replie et rouvre le rail, comme dans les éditeurs graphiques.
    // Le garde-fou en tête de `onKey` fait tout le travail : un `[` tapé dans le
    // champ de recherche de la palette ou dans une note Lexxy (contentEditable)
    // n'arrive jamais jusqu'ici.
    else if (e.key === "[") this.toggleRail()
  }

  // ── Tracé ─────────────────────────────────────────────────────────────
  addDraftPoint(p) {
    const first = this.draftPoints[0]
    const minPts = this.tool === "access" ? 2 : 3
    if (first && this.draftPoints.length >= minPts && this.tool !== "access") {
      const d = Math.hypot(p.x - first[0], p.y - first[1])
      if (d < 18 / this.cam.s) { this.finishDraft(); return }
    }
    this.draftPoints.push([p.x, p.y])
    this.renderDraft()
  }

  renderDraft() {
    const pts = this.draftPoints.map((p) => p.join(",")).join(" ")
    const dots = this.draftPoints.map(([x, y], i) =>
      `<circle cx="${x}" cy="${y}" r="${i === 0 ? 7 : 5}" fill="#fff" stroke="#5b5781" stroke-width="2.5"></circle>`
    ).join("")
    this.draftTarget.innerHTML =
      `<polyline points="${pts}" fill="none" stroke="#5b5781" stroke-width="2.5" stroke-dasharray="7 5"></polyline>${dots}`
  }

  finishDraft() {
    const minPts = this.tool === "access" ? 2 : 3
    if (this.draftPoints.length < minPts) { this.cancelDraft(); return }
    const norm = this.draftPoints.map((p) => this.normalized({ x: p[0], y: p[1] }))
    if (this.tool === "patch") {
      this.patchVerticesTarget.value = JSON.stringify(norm)
      this.patchFormTarget.requestSubmit()
    } else {
      this.featureKindTarget.value = this.tool
      this.featurePointsTarget.value = JSON.stringify(norm)
      this.featureFormTarget.requestSubmit()
    }
    this.draftPoints = []
  }

  cancelDraft() {
    this.draftPoints = []
    if (this.hasDraftTarget) this.draftTarget.innerHTML = ""
  }

  placeFeature(kind, p) {
    this.featureKindTarget.value = kind
    this.featurePointsTarget.value = JSON.stringify([ this.normalized(p) ])
    this.featureFormTarget.requestSubmit()
  }

  // ── #1384 (ISC-1481/1482) : CRÉER SANS RECHARGER ──────────────────────
  //
  // Retour d'usage de Michael, 2026-09-26 : 87 plants à placer un par un sur un
  // plan zoomé, et la caméra qui repartait de zéro à chaque dépôt. Les quatre
  // formulaires cachés du canvas (plant isolé, patch, élément, commentaire)
  // soumettaient en natif : POST, redirection, rechargement complet, `connect()`
  // et sa caméra neuve. Ils sont désormais interceptés ICI, et partent en
  // `fetch` JSON — la même action serveur, les mêmes gardes, la même diffusion
  // aux autres sessions. Puis la scène se rafraîchit sous la caméra
  // (`refreshLayers`, le chemin des mutations live) et le panneau de l'objet
  // créé s'ouvre, comme au retour de la redirection.
  //
  // L'outil revient à Sélection, comme le rechargement le faisait : le patch
  // tracé arrive sélectionné, poignées posées, et ses poignées ne répondent qu'à
  // cet outil.
  async submitCanvasForm(event) {
    event.preventDefault()
    const form = event.currentTarget
    const kind = form.dataset.canvasCreate
    if (form.dataset.enVol === "1") return
    form.dataset.enVol = "1"
    this.markSaving()
    let response
    try {
      response = await fetch(form.action, {
        method: "POST",
        body: new FormData(form),
        headers: {
          "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
        }
      })
    } catch {
      this.markError()
      return
    } finally {
      delete form.dataset.enVol
    }
    const data = await response.json().catch(() => ({}))
    if (!response.ok) {
      this.markError()
      if (data.error) this.toast(data.error, { testid: "editor-toast", ms: 8000, alerte: true })
      else if (response.status === 403) this.showReaderToast()
      return
    }
    this.markSaved()
    if (kind === "annotation") this.resetAnnotationComposer()
    if (this.tool !== "select") this.setTool(null, "select")
    await this.refreshLayers()
    this.openCreated(kind, data)
    if (data.notice) this.toast(data.notice, { testid: "editor-toast", ms: 4000 })
  }

  // Le panneau que la redirection ouvrait au retour (`?selected=`, `?marker=`,
  // `?feature=`, `?annotation=`), ouvert sur place. Le commentaire ne recentre
  // PAS la caméra, contrairement au lien profond `?annotation=` : on vient de
  // le poser sous ses yeux.
  openCreated(kind, data) {
    if (!data?.id) return
    const id = String(data.id)
    if (kind === "patch") {
      this.select(id)
    } else if (kind === "feature") {
      const g = this.worldTarget.querySelector(`[data-feature-id="${CSS.escape(id)}"]`)
      if (g) this.openFeature(g)
      else this.openSelectionFrame(data.url)
    } else {
      this.deselect()
      this.openSelectionFrame(data.url)
    }
  }

  // ── Sélection & sommets ───────────────────────────────────────────────
  selectPatch(event) {
    if (this.tool !== "select") return
    const g = event.currentTarget.closest("[data-patch-id]")
    if (g) this.select(g.dataset.patchId)
  }

  select(recordingId) {
    this.deselect()
    const g = this.worldTarget.querySelector(`[data-patch-id="${recordingId}"]`)
    if (!g) return
    this.highlightPatch(g)
    this.syncRail(recordingId)
    this.openSelectionFrame(g.dataset.url)
  }

  // Le contour et les poignées d'un patch sélectionné — sans toucher au
  // panneau. #1384 : le rafraîchissement de la scène le rappelle sur le nœud
  // neuf, le panneau ouvert n'a pas à se recharger pour autant.
  highlightPatch(g) {
    const polygon = g.querySelector("polygon")
    if (!polygon) return
    this.selectedEl = g
    this.selectedUrl = g.dataset.url
    polygon.dataset.baseStroke = polygon.getAttribute("stroke")
    polygon.setAttribute("stroke", "#ffffff")
    polygon.setAttribute("stroke-width", "4.5")
    this.vertices = polygon.getAttribute("points").split(" ").map((s) => s.split(",").map(Number))
    this.renderHandles()
  }

  // #1193 (ISC-1220) — LA RACINE DU DÉFAUT ÉTAIT ICI. `deselect()` repeignait le
  // contour, vidait les poignées et rendait `selectedEl` à null, mais ne touchait
  // JAMAIS au cadre `cn-selection` : les huit écritures de ce cadre sont toutes
  // des `frameTarget.src = …`, aucune ne le vide. Le panneau tenait donc 320 px
  // du plan jusqu'au rechargement de la page — même après Échap, même après un
  // clic ailleurs. La sélection et son panneau sont UNE SEULE ET MÊME CHOSE :
  // ils ne peuvent plus diverger.
  deselect() {
    this.syncRail(null)
    this.clearFeatureHalo()
    this.clearSelectionFrame()
    if (!this.selectedEl) return
    const polygon = this.selectedEl.querySelector("polygon")
    polygon.setAttribute("stroke", polygon.dataset.baseStroke || "#5b5781")
    polygon.setAttribute("stroke-width", "2.5")
    this.selectedEl = null
    this.vertices = null
    this.handlesTarget.innerHTML = ""
  }

  // ── F2 : éléments de calque (eau, accès, structure, faune) ────────────
  // Un élément posé se DÉCRIT — libellé sur le plan, note dans le panneau.
  selectFeature(event) {
    if (this.tool !== "select") return
    const g = event.target.closest("[data-feature-id]")
    if (g) this.openFeature(g)
  }

  selectFeatureById(recordingId) {
    const g = this.worldTarget.querySelector(`[data-feature-id="${CSS.escape(recordingId)}"]`)
    if (g) this.openFeature(g)
  }

  openFeature(g) {
    this.deselect()
    this.clearFeatureHalo()
    g.classList.add("cn-feature-selected")
    this.openSelectionFrame(g.dataset.url)
  }

  clearFeatureHalo() {
    this.element.querySelectorAll(".cn-feature-selected").forEach((el) => el.classList.remove("cn-feature-selected"))
  }

  // ── #1193 : TOUT PANNEAU QUI RECOUVRE LE PLAN SE FERME ────────────────
  //
  // « Tout panneau qui apparaît sur le plan devrait pouvoir être masqué »
  // (Michael, 2026-09-10). C'est une RÈGLE, pas huit rustines : le geste est
  // écrit UNE FOIS ici, et un panneau se déclare dans la vue en portant
  // `data-canvas-panel`. La croix (partiel `_panel_close`) ne sait rien de ce
  // qu'elle ferme — elle remonte jusqu'à la carte déclarée. Un neuvième panneau
  // n'écrit donc aucune ligne de JavaScript, et la garde
  // `test/integration/conceptio_panneaux_fermables_test.rb` refuse toute carte
  // flottante non déclarée : c'est la FORME qui est gardée, pas les noms.
  PANNEAUX = "[data-canvas-panel]"

  // La croix. `closest` : elle est posée DANS la carte qu'elle ferme.
  closePanel(event) {
    event.preventDefault()
    this.dismissPanel(event.currentTarget.closest(this.PANNEAUX))
  }

  // Fermer un panneau. Rend `true` s'il était ouvert et s'est fermé — c'est ce
  // que lit Échap pour savoir s'il doit poursuivre sa chaîne.
  dismissPanel(panneau) {
    if (!panneau || !this.panelOpen(panneau)) return false
    // ISC-1222 — FERMER NE DÉTRUIT RIEN. Les champs de ces panneaux
    // s'enregistrent « en quittant le champ » (`onchange` → `requestSubmit`) :
    // on rend donc le focus AVANT de fermer, et la frappe en cours part au
    // serveur au lieu de disparaître avec la carte.
    const actif = document.activeElement
    if (actif && actif !== panneau && panneau.contains(actif)) actif.blur()

    // Le panneau peut nommer SON geste de fermeture — celui qui range aussi son
    // état (les 2 points d'une échelle, le brouillon d'un commentaire).
    const nom = panneau.dataset.panelDismiss
    if (nom && typeof this[nom] === "function") { this[nom](); return true }

    const tiroir = panneau.closest("details")
    if (tiroir) { tiroir.open = false; return true }

    panneau.classList.add("hidden")
    panneau.classList.remove("flex")
    return true
  }

  // Un panneau est ouvert selon la mécanique de sa famille — trois familles, pas
  // dix : le tiroir `<details>`, le cadre Turbo de la sélection, et la carte que
  // l'on montre en retirant `hidden`.
  panelOpen(panneau) {
    const tiroir = panneau.closest("details")
    if (tiroir) return tiroir.open
    if (panneau.dataset.canvasPanel === "selection") {
      return !!(this.hasFrameTarget && this.frameTarget.firstElementChild)
    }
    return !panneau.classList.contains("hidden")
  }

  // Fermer tout ce qui recouvre le plan. Rend le NOMBRE de panneaux fermés.
  //
  // #1384 (ISC-1490) — SAUF UN PANNEAU QUI SE DÉCLARE `data-panel-sticky`. Le
  // panneau « Ajuster la pose » d'un fond se travaille EN REGARDANT le plan :
  // un clic dessus, un Échap, un zoom le refermaient au milieu du calage. Il ne
  // se ferme qu'à sa croix, qui appelle `dismissPanel` directement. C'est une
  // exclusion DÉCLARÉE dans la vue, lue ici — pas un nom de panneau recopié
  // dans ce contrôleur ; tous les autres panneaux gardent la règle de #1193.
  dismissPanels() {
    return [ ...this.element.querySelectorAll(`${this.PANNEAUX}:not([data-panel-sticky])`) ]
      .reduce((n, panneau) => this.dismissPanel(panneau) ? n + 1 : n, 0)
  }

  // ISC-1223 — ouvrir un tiroir referme les autres. Ni un ancêtre ni un
  // descendant : un `<details>` imbriqué (« Orientation » dans « Paramètres de
  // la vue », le renommage d'un croquis) ne doit pas refermer son hôte. Le test
  // porte sur la FORME — « un `<details>` qui contient un panneau déclaré » —
  // donc les disclosures internes ne sont même pas candidates.
  onPanelToggle(event) {
    const tiroir = event.target
    if (!tiroir.matches?.(`details:has(${this.PANNEAUX})`) || !tiroir.open) return
    this.element.querySelectorAll(`details:has(${this.PANNEAUX})[open]`).forEach((autre) => {
      if (autre === tiroir || autre.contains(tiroir) || tiroir.contains(autre)) return
      autre.open = false
    })
  }

  // Le cadre `cn-selection` rendu VIDE : le `<aside>` disparaît avec lui
  // (`:not(:has(turbo-frame>*))`) et le plan récupère ses 320 px — la bottom
  // sheet se referme sous `md`. `src` part aussi, et c'est indispensable : sans
  // cela, re-cliquer le MÊME élément réécrirait la même URL, que Turbo ignore
  // comme un non-changement, et le panneau ne reviendrait jamais.
  clearSelectionFrame() {
    if (!this.hasFrameTarget) return false
    const avaitQuelqueChose = !!this.frameTarget.firstElementChild || this.frameTarget.hasAttribute("src")
    this.frameTarget.innerHTML = ""
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    // Une soumission peut être EN VOL au moment où l'on ferme : c'est même le
    // cas NORMAL (ISC-1222 — la frappe part au serveur quand on quitte le
    // champ, et quitter le champ est précisément ce que fait le clic sur la
    // croix). Sa réponse vise ce cadre et le rouvrirait dans le dos de
    // l'utilisateur. Le drapeau dit « fermé » jusqu'à la prochaine sélection ;
    // `openSelectionFrame` est le SEUL endroit qui le lève.
    this.frameTarget.dataset.closed = "1"
    return avaitQuelqueChose
  }

  // La seule écriture du cadre de sélection. Elle existe pour que « ouvert » et
  // « fermé » soient deux gestes symétriques au même endroit : avant #1193, huit
  // lignes éparses écrivaient `frameTarget.src` et pas une seule ne savait
  // refermer.
  openSelectionFrame(url) {
    if (!this.hasFrameTarget || !url) return
    delete this.frameTarget.dataset.closed
    this.frameTarget.src = url
  }

  // Le filet du drapeau : la réponse en vol arrive, on la re-vide aussitôt.
  onSelectionFrameLoad() {
    if (!this.hasFrameTarget || this.frameTarget.dataset.closed !== "1") return
    this.frameTarget.innerHTML = ""
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
  }

  // La croix de l'aide au tracé : elle rend le plan ET l'outil Sélection —
  // fermer une bande que le geste suivant rouvrirait ne fermerait rien.
  cancelDraw() {
    this.cancelDraft()
    this.setTool(null, "select")
  }

  // ── Rail palette (ISC-497) ────────────────────────────────────────────
  // Les formulaires « + » du rail visent le patch sélectionné : la sélection
  // remplit leur cible et arme les boutons ; la désélection les désarme.
  // Le « + » du rail ne se DÉSACTIVE plus quand rien n'est sélectionné (F1) :
  // il pose alors un sujet isolé. Un bouton grisé sur toute une palette, c'était
  // dire « il n'y a rien à faire ici » à qui voulait justement poser un arbre.
  // Seule l'infobulle change — le geste n'est pas le même, il doit se lire.
  syncRail(recordingId) {
    this.element.querySelectorAll("[data-rail-patch-input]").forEach((i) => { i.value = recordingId || "" })
    this.element.querySelectorAll("[data-rail-add]").forEach((b) => {
      b.title = recordingId ? b.dataset.titleCompose : b.dataset.titleIsolated
    })
  }

  railDragStart(event) {
    event.dataTransfer.setData("text/plain", event.currentTarget.dataset.paletteItemId)
    event.dataTransfer.effectAllowed = "copy"
  }

  // ── F1 : poser un SUJET ISOLÉ ─────────────────────────────────────────
  // « Il y a des éléments isolés, qui doivent pouvoir être placés sur le plan
  // sans qu'ils se trouvent dans un patch. » Le geste est le même que celui de
  // la composition — on glisse un specimen du rail — et c'est L'ENDROIT DU
  // DÉPÔT qui décide : dans un patch, il rejoint sa composition (comme la zone
  // de dépôt du panneau) ; hors patch, il devient un sujet isolé.
  stageDragOver(event) {
    event.preventDefault()
    event.dataTransfer.dropEffect = "copy"
  }

  stageDrop(event) {
    event.preventDefault()
    const itemId = event.dataTransfer.getData("text/plain")
    if (!itemId) return
    if (this.readerValue) { this.showReaderToast(); return }

    const p = this.worldPoint(event)
    const patch = this.patchAt(p)
    if (patch) {
      this.select(patch.dataset.patchId)
      const form = this.element.querySelector(`[data-rail-row][data-palette-item-id="${CSS.escape(itemId)}"] form`)
      if (form) form.requestSubmit()
      return
    }
    this.placeIsolated(itemId, this.normalized(p))
  }

  // Le patch sous un point du monde — `elementFromPoint` ne convient pas ici
  // (l'étiquette et les marqueurs le masquent) : on interroge les polygones.
  patchAt(p) {
    const groups = [...this.worldTarget.querySelectorAll("[data-patch-id]")]
    return groups.reverse().find((g) => {
      const polygon = g.querySelector("polygon")
      if (!polygon) return false
      const pts = polygon.getAttribute("points").split(" ").map((s) => s.split(",").map(Number))
      let inside = false
      for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
        const [xi, yi] = pts[i]
        const [xj, yj] = pts[j]
        if ((yi > p.y) !== (yj > p.y) && p.x < ((xj - xi) * (p.y - yi)) / (yj - yi) + xi) inside = !inside
      }
      return inside
    })
  }

  placeIsolated(itemId, [x, y]) {
    if (!this.hasIsolatedFormTarget) return
    this.isolatedItemIdTarget.value = itemId
    this.isolatedXTarget.value = x.toFixed(4)
    this.isolatedYTarget.value = y.toFixed(4)
    this.isolatedFormTarget.requestSubmit()
  }

  // Le pendant du dépôt, au doigt et au clavier : le « + » du rail pose le
  // sujet au centre de la vue courante quand aucun patch n'est sélectionné —
  // on le fait ensuite glisser à sa place.
  addFromRail(event) {
    const row = event.currentTarget.closest("[data-rail-row]")
    // Un patch est sélectionné : le formulaire du rail fait foi (composition).
    if (row?.querySelector("[data-rail-patch-input]")?.value) return
    // #1384 — le formulaire du rail vise la COMPOSITION d'un patch : sans
    // patch, il n'a rien à envoyer. La navigation qui suivait la pose masquait
    // son départ ; sans elle, il partirait pour rien dans le cadre du panneau.
    event.preventDefault()
    if (this.readerValue) { this.showReaderToast(); return }
    const itemId = row?.dataset.paletteItemId
    if (!itemId) return
    const cx = (this.W / 2 - this.cam.x) / this.cam.s
    const cy = (this.H / 2 - this.cam.y) / this.cam.s
    this.placeIsolated(itemId, this.normalized({ x: cx, y: cy }))
  }

  // F4 — le panneau d'un plant, au double-clic : rare, donc discret.
  openMarker(event) {
    const g = event.target.closest("[data-marker-id]")
    if (g) this.openSelectionFrame(g.dataset.url)
  }

  // ── #1320 : chercher ET ne voir que ce qu'il reste à placer ────────────
  // Les deux filtres se COMBINENT — ils vivaient dans le même geste de
  // session, ils doivent s'additionner : chercher « cassis » puis demander « à
  // placer » ne doit pas rendre les lignes que la recherche venait d'écarter.
  // L'état tient sur le contrôleur, jamais persisté (comme la recherche).
  filterRail(event) {
    this.railNeedle = event.target.value.trim().toLowerCase()
    this.applyRailFilters()
  }

  toggleRailPending(event) {
    this.railPendingOnly = !this.railPendingOnly
    event.currentTarget.setAttribute("aria-pressed", String(this.railPendingOnly))
    this.applyRailFilters()
  }

  // Un DÉPASSEMENT reste visible sous le filtre : on le regarde, on ne le range
  // pas. Seules les lignes « tout est placé » s'effacent.
  applyRailFilters() {
    const needle = this.railNeedle || ""
    this.element.querySelectorAll("[data-rail-row]").forEach((row) => {
      const offSearch = Boolean(needle) && !row.dataset.search.includes(needle)
      const offPending = Boolean(this.railPendingOnly) && row.dataset.railState === "complete"
      row.classList.toggle("hidden", offSearch || offPending)
    })
  }

  renderHandles() {
    this.handlesTarget.innerHTML = this.vertices.map(([x, y], i) =>
      `<circle cx="${x}" cy="${y}" r="7" fill="#fff" stroke="#5b5781" stroke-width="2.5" style="cursor:move" data-vertex-index="${i}"></circle>`
    ).join("")
  }

  moveVertex(e) {
    const p = this.worldPoint(e)
    const x = Math.min(Math.max(p.x, 0), this.W)
    const y = Math.min(Math.max(p.y, 0), this.H)
    this.vertices[this.dragVertex.idx] = [x, y]
    const polygon = this.selectedEl.querySelector("polygon")
    polygon.setAttribute("points", this.vertices.map((v) => v.join(",")).join(" "))
    const handle = this.handlesTarget.querySelector(`[data-vertex-index="${this.dragVertex.idx}"]`)
    handle.setAttribute("cx", x)
    handle.setAttribute("cy", y)
    this.markSaving()
  }

  persistVertices() {
    if (!this.selectedUrl || !this.vertices) return
    const norm = this.vertices.map((v) => this.normalized({ x: v[0], y: v[1] }))
    fetch(this.selectedUrl, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: JSON.stringify({ patch: { vertices: norm } })
    }).then((r) => (r.ok ? this.markSaved() : this.markError()))
      .catch(() => this.markError())
  }

  showReaderToast() {
    this.toast(this.readerToastValue, { testid: "reader-toast", ms: 4000 })
  }

  markSaving() { this.saveStateTarget.textContent = this.savingValue }
  markSaved() { this.saveStateTarget.textContent = this.savedValue }
  markError() { this.saveStateTarget.textContent = "⚠︎" }

  // ── T6 : drag des marqueurs placés ────────────────────────────────────
  moveMarker(e) {
    const p = this.worldPoint(e)
    const x = Math.min(Math.max(p.x, 0), this.W)
    const y = Math.min(Math.max(p.y, 0), this.H)
    this.dragMarker.x = x / this.W
    this.dragMarker.y = y / this.H
    this.dragMarker.el.setAttribute("transform", `translate(${x} ${y})`)
    this.markSaving()
  }

  persistMarker(drag) {
    if (drag.x === undefined) { this.markSaved(); return }
    fetch(drag.url, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: JSON.stringify({ plant_marker: { x: drag.x, y: drag.y } })
    }).then((r) => (r.ok ? this.markSaved() : this.markError()))
      .catch(() => this.markError())
  }

  // ── T6 : calage d'échelle (2 points + distance) ───────────────────────
  startScale() { this.setTool(null, "scale") }

  addScalePoint(p) {
    this.scalePoints ||= []
    if (this.scalePoints.length >= 2) return
    this.scalePoints.push([ p.x, p.y ])
    this.renderScalePoints()
    if (this.scalePoints.length === 2) {
      this.scalePanelTarget.classList.remove("hidden")
      this.scalePanelTarget.classList.add("flex")
      this.scaleDistanceTarget.focus()
    }
  }

  renderScalePoints() {
    const dots = (this.scalePoints || []).map(([ x, y ]) =>
      `<g transform="translate(${x} ${y})"><circle r="8" fill="#fff" stroke="#b45309" stroke-width="3"></circle><circle r="2" fill="#b45309"></circle></g>`
    ).join("")
    const line = this.scalePoints?.length === 2
      ? `<line x1="${this.scalePoints[0][0]}" y1="${this.scalePoints[0][1]}" x2="${this.scalePoints[1][0]}" y2="${this.scalePoints[1][1]}" stroke="#b45309" stroke-width="2.5" stroke-dasharray="8 5"></line>`
      : ""
    this.draftTarget.innerHTML = line + dots
  }

  submitScale() {
    const d = Number(this.scaleDistanceTarget.value)
    if (!(d > 0) || this.scalePoints?.length !== 2) return
    const [ a, b ] = this.scalePoints
    this.scaleAxTarget.value = (a[0] / this.W).toFixed(5)
    this.scaleAyTarget.value = (a[1] / this.H).toFixed(5)
    this.scaleBxTarget.value = (b[0] / this.W).toFixed(5)
    this.scaleByTarget.value = (b[1] / this.H).toFixed(5)
    this.scaleDistanceFieldTarget.value = d
    this.scaleFormTarget.requestSubmit()
  }

  // ── T7a : commentaires ancrés ─────────────────────────────────────────
  startAnnotation(p) {
    this.annotationPoint = [ p.x / this.W, p.y / this.H ]
    this.draftTarget.innerHTML =
      `<g transform="translate(${p.x} ${p.y})"><path d="M0,0 C-9,-14 -14,-18 -14,-26 A14,14 0 1,1 14,-26 C14,-18 9,-14 0,0 Z" fill="#5b5781" stroke="#fff" stroke-width="2" opacity="0.85"></path></g>`
    this.annotationPanelTarget.classList.remove("hidden")
    this.annotationPanelTarget.classList.add("flex")
    this.annotationBodyTarget.focus()
  }

  submitAnnotation() {
    const body = this.annotationBodyTarget.value.trim()
    if (!body || !this.annotationPoint) return
    this.annotationXTarget.value = this.annotationPoint[0].toFixed(5)
    this.annotationYTarget.value = this.annotationPoint[1].toFixed(5)
    this.annotationBodyFieldTarget.value = body
    this.annotationFormTarget.requestSubmit()
  }

  cancelAnnotation() {
    this.resetAnnotationComposer()
    this.setTool(null, "select")
  }

  // Le composeur rangé : point, texte, épingle provisoire, carte. #1384 — la
  // pose réussie le range aussi, puisque la page ne se recharge plus pour le
  // faire à sa place.
  resetAnnotationComposer() {
    this.annotationPoint = null
    this.annotationBodyTarget.value = ""
    this.draftTarget.innerHTML = ""
    this.annotationPanelTarget.classList.add("hidden")
    this.annotationPanelTarget.classList.remove("flex")
  }

  openAnnotation(event) {
    const g = event.currentTarget
    this.openSelectionFrame(g.dataset.url)
  }

  openAnnotationsPanel(event) {
    this.openSelectionFrame(event.params.annotationsUrl)
  }

  // ── T7c : versions ────────────────────────────────────────────────────
  openVersionComposer() {
    if (this.readerValue) { this.showReaderToast(); return }
    this.versionPanelTarget.classList.remove("hidden")
    this.versionPanelTarget.classList.add("flex")
  }

  closeVersionComposer() {
    this.versionPanelTarget.classList.add("hidden")
    this.versionPanelTarget.classList.remove("flex")
  }

  openVersionsPanel(event) {
    this.openSelectionFrame(event.params.versionsUrl)
  }

  // Clic sur une ligne du panneau : le frame suit le lien lui-même ; ici on
  // recadre seulement la caméra sur l'ancre.
  focusAnnotation(event) {
    const { annotationX, annotationY } = event.currentTarget.dataset
    if (annotationX === undefined) return
    const x = Number(annotationX) * this.W
    const y = Number(annotationY) * this.H
    const s = Math.max(this.cam.s, 1.6)
    this.cam = { x: this.W / 2 - s * x, y: this.H / 2 - s * y, s }
    this.applyCam()
  }

  centerOnPin(pin) {
    const t = pin.getAttribute("transform")
    const m = t && t.match(/translate\(([\d.]+) ([\d.]+)\)/)
    if (!m) return
    const s = Math.max(this.cam.s, 1.6)
    this.cam = { x: this.W / 2 - s * Number(m[1]), y: this.H / 2 - s * Number(m[2]), s }
    this.applyCam()
  }

  cancelScale() {
    this.scalePoints = []
    this.draftTarget.innerHTML = ""
    this.scalePanelTarget.classList.add("hidden")
    this.scalePanelTarget.classList.remove("flex")
    this.setTool(null, "select")
  }

  // ── ISC-602→606 : les croquis à main levée ────────────────────────────
  //
  // La donnée est le TRAIT vectoriel ({tool, color, size, points[[x,y,p]]},
  // coordonnées normalisées 0..1, pression par point) ; le rendu est 100 %
  // client — le serveur émet les données dans `data-strokes`, ce contrôleur
  // dessine. Un calque touché pendant la session appartient à `sketchLocal` :
  // c'est LUI qui fait foi au re-rendu (l'autosave peut être en vol quand un
  // refresh arrive), le serveur fait foi pour les calques qu'on n'a pas touchés.

  sketchLayerEls() { return [...this.worldTarget.querySelectorAll("[data-sketch-layer]")] }

  sketchLayerEl(id) {
    return this.worldTarget.querySelector(`[data-sketch-layer="${CSS.escape(String(id))}"]`)
  }

  sketchStrokesFor(id) {
    if (this.sketchLocal.has(String(id))) return this.sketchLocal.get(String(id))
    const el = this.sketchLayerEl(id)
    try { return JSON.parse(el?.dataset?.strokes || "[]") } catch { return [] }
  }

  renderSketchLayers() {
    this.sketchLayerEls().forEach((el) => {
      const id = el.dataset.sketchLayer
      const strokes = this.sketchStrokesFor(id)
      const kind = el.dataset.kind
      el.innerHTML = strokes.map((s) => this.strokePath(s, { kind })).join("")
      el.style.display = this.sketchEyeOpen(id) ? "" : "none"
    })
  }

  redrawSketchLayer(id) {
    const el = this.sketchLayerEl(id)
    if (!el) return
    const kind = el.dataset.kind
    el.innerHTML = this.sketchStrokesFor(id).map((s) => this.strokePath(s, { kind })).join("")
  }

  // Le contour du trait. perfect-freehand quand il est là (largeur variable
  // sous la pression — pression simulée par la vitesse quand tous les points
  // sont à 0,5 : c'est la signature d'une souris) ; polyligne ronde sinon.
  // Le surligneur garde une largeur constante et une encre translucide.
  strokePath(stroke, { last = true, kind = "sketch" } = {}) {
    if (!Array.isArray(stroke.points) || !stroke.points.length) return ""
    const pts = stroke.points.map(([x, y, p]) => [x * this.W, y * this.H, p])
    const opacity = stroke.tool === "marker" ? 0.45 : 1
    // #752 — UN ARPENTAGE NE SE LISSE PAS. perfect-freehand arrondit les angles
    // (streamline tire le trait vers sa moyenne) : joli sur une note à main
    // levée, faux sur un chemin géoréférencé, où un coin adouci déplace le
    // tracé de plusieurs mètres au sol. Le genre `track` sort donc en polyligne
    // exacte — la donnée du serveur, sommet pour sommet.
    if (this.freehand && kind !== "track") {
      const simulate = pts.every((p) => p[2] === 0.5)
      const outline = this.freehand(pts, {
        size: stroke.size, thinning: stroke.tool === "marker" ? 0 : 0.55,
        smoothing: 0.6, streamline: 0.4, simulatePressure: simulate, last
      })
      return `<path d="${this.outlineToPath(outline)}" fill="${stroke.color}" fill-opacity="${opacity}" stroke="none"></path>`
    }
    const d = `M ${pts.map((p) => `${p[0].toFixed(2)},${p[1].toFixed(2)}`).join(" L ")}`
    return `<path d="${d}" fill="none" stroke="${stroke.color}" stroke-opacity="${opacity}" stroke-width="${stroke.size}" stroke-linecap="round" stroke-linejoin="round"></path>`
  }

  outlineToPath(points) {
    if (!points.length) return ""
    const d = points.reduce(
      (acc, [x0, y0], i, arr) => {
        const [x1, y1] = arr[(i + 1) % arr.length]
        acc.push(x0.toFixed(2), y0.toFixed(2), ((x0 + x1) / 2).toFixed(2), ((y0 + y1) / 2).toFixed(2))
        return acc
      },
      ["M", points[0][0].toFixed(2), points[0][1].toFixed(2), "Q"]
    )
    d.push("Z")
    return d.join(" ")
  }

  // ── Le geste ──────────────────────────────────────────────────────────
  beginStroke(e) {
    const p = this.worldPoint(e)
    this.sketchDrawing = { points: [[p.x, p.y, this.pressureOf(e)]] }
    this.renderDrawingDraft()
  }

  extendStroke(e) {
    // Les événements coalescés portent TOUS les échantillons du stylet entre
    // deux frames — sans eux, un trait rapide sort en segments cassés.
    const events = e.getCoalescedEvents ? e.getCoalescedEvents() : [e]
    const pts = this.sketchDrawing.points
    events.forEach((ev) => {
      const p = this.worldPoint(ev)
      const prev = pts[pts.length - 1]
      if (Math.hypot(p.x - prev[0], p.y - prev[1]) < 0.6) return
      pts.push([p.x, p.y, this.pressureOf(ev)])
    })
    this.renderDrawingDraft()
  }

  renderDrawingDraft() {
    const d = this.sketchDrawing
    if (!d) return
    const preview = {
      tool: this.sketch.mode, color: this.sketch.color, size: this.sketch.size,
      points: d.points.map(([x, y, p]) => [x / this.W, y / this.H, p])
    }
    this.draftTarget.innerHTML = this.strokePath(preview, { last: false })
  }

  async finishStroke() {
    const d = this.sketchDrawing
    this.sketchDrawing = null
    if (!d) return
    this.draftTarget.innerHTML = ""
    const clamp01 = (v) => Math.min(Math.max(v, 0), 1)
    const stroke = {
      tool: this.sketch.mode, color: this.sketch.color, size: this.sketch.size,
      points: d.points.map(([x, y, p]) => [
        Number(clamp01(x / this.W).toFixed(4)), Number(clamp01(y / this.H).toFixed(4)), Number(clamp01(p).toFixed(3))
      ])
    }
    const layerId = await this.ensureActiveSketchLayer()
    if (!layerId) return
    const strokes = this.sketchStrokesFor(layerId)
    strokes.push(stroke)
    this.sketchLocal.set(String(layerId), strokes)
    this.sketchUndo.push({ layerId: String(layerId), stroke })
    // Dessiner rallume le calque qu'on avait éteint : un trait invisible
    // passerait pour un trait perdu.
    this.setSketchEye(layerId, true)
    this.redrawSketchLayer(layerId)
    this.scheduleSketchSave(layerId)
  }

  pressureOf(e) {
    const p = Number(e.pressure)
    return Number.isFinite(p) && p > 0 ? p : 0.5
  }

  // ── La gomme (calque ACTIF seulement — ISC-606) ───────────────────────
  eraseAt(e) {
    // Sans calque actif désigné, le plus récent fait l'affaire — une gomme
    // muette parce qu'on n'a jamais ouvert le panneau serait inexplicable.
    let id = this.sketchPrefs.active
    if (!id || !this.sketchLayerEl(id)) {
      id = this.sketchLayerEls().at(-1)?.dataset?.sketchLayer
      if (id) this.setSketchActive(id)
    }
    if (!id || !this.sketchLayerEl(id)) return
    const p = this.worldPoint(e)
    const strokes = this.sketchStrokesFor(id)
    const kept = strokes.filter((s) => !this.strokeHit(s, p))
    if (kept.length === strokes.length) return
    this.sketchLocal.set(String(id), kept)
    this.redrawSketchLayer(id)
    this.scheduleSketchSave(id)
  }

  // La distance se mesure aux SEGMENTS, pas aux points : un trait rapide n'a
  // que des points espacés, et une gomme qui ne touche qu'aux sommets laisse
  // l'entre-deux ingommable (mesuré au navigateur réel, passe ISC-606).
  strokeHit(stroke, p) {
    const reach = stroke.size / 2 + 8 / this.cam.s
    const pts = stroke.points.map(([x, y]) => [x * this.W, y * this.H])
    if (pts.length === 1) return Math.hypot(pts[0][0] - p.x, pts[0][1] - p.y) < reach
    for (let i = 0; i < pts.length - 1; i++) {
      if (this.segmentDistance(pts[i], pts[i + 1], p) < reach) return true
    }
    return false
  }

  segmentDistance([ax, ay], [bx, by], p) {
    const dx = bx - ax
    const dy = by - ay
    const len2 = dx * dx + dy * dy
    const t = len2 ? Math.min(Math.max(((p.x - ax) * dx + (p.y - ay) * dy) / len2, 0), 1) : 0
    return Math.hypot(ax + t * dx - p.x, ay + t * dy - p.y)
  }

  sketchUndoLast() {
    const entry = this.sketchUndo.pop()
    if (!entry) return
    const strokes = this.sketchStrokesFor(entry.layerId)
    const idx = strokes.indexOf(entry.stroke)
    if (idx === -1) return
    strokes.splice(idx, 1)
    this.sketchLocal.set(entry.layerId, strokes)
    this.redrawSketchLayer(entry.layerId)
    this.scheduleSketchSave(entry.layerId)
  }

  // ── Autosave (PATCH débouncé par calque, ISC-603) ─────────────────────
  scheduleSketchSave(layerId) {
    this.markSaving()
    // #751 — LE MIROIR LOCAL N'ATTEND PAS LE DÉBOUNCE. Les 600 ms existent pour
    // épargner le RÉSEAU ; IndexedDB est local et coûte quelques microsecondes.
    // Mesuré au banc : sans cette ligne, un trait dessiné puis synchronisé dans
    // la même seconde partait au serveur avec le calque VIDE — la file rejouait
    // l'état d'avant le trait. Ce qui est sous les yeux est en magasin, tout de
    // suite ; c'est le réseau qui patiente, jamais la donnée.
    this.mirrorSketchOffline(layerId, this.sketchStrokesFor(layerId))
    clearTimeout(this.sketchSaveTimers.get(String(layerId)))
    this.sketchSaveTimers.set(String(layerId), setTimeout(() => this.saveSketchLayer(layerId), 600))
  }

  saveSketchLayer(layerId, { keepalive = false } = {}) {
    const el = this.sketchLayerEl(layerId)
    if (!el) return
    const strokes = this.sketchStrokesFor(layerId)
    el.dataset.strokes = JSON.stringify(strokes)
    // #751 — LE MIROIR LOCAL D'ABORD. En mode offline, un trait dessiné sur le
    // terrain ne doit à aucun moment dépendre du réseau pour survivre à la
    // fermeture de l'app. Hors mode offline, cet appel ne fait rien : le chemin
    // d'enregistrement reste EXACTEMENT celui d'avant.
    this.mirrorSketchOffline(layerId, strokes)
    // Un calque né hors ligne n'a pas encore d'URL serveur : sa vérité est le
    // magasin local, et la file s'occupera du reste.
    if (!el.dataset.url) { this.markSaved(); return }
    fetch(el.dataset.url, {
      method: "PATCH", keepalive,
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      },
      body: JSON.stringify({ sketch_layer: { strokes } })
    }).then((r) => {
      if (r.ok) { this.mirrorSketchOffline(layerId, strokes, { dirty: false }); this.markSaved() } else this.markError()
    }).catch(() => this.markError())
  }

  flushSketchSaves() {
    this.sketchSaveTimers?.forEach((timer, layerId) => {
      clearTimeout(timer)
      this.saveSketchLayer(layerId, { keepalive: true })
    })
    this.sketchSaveTimers?.clear()
  }

  // ── Les calques : actif, yeux, création (ISC-605) ─────────────────────
  async ensureActiveSketchLayer() {
    // #751 — HORS LIGNE, LE CRAYON N'ÉCRIT QUE DANS UN CALQUE NÉ HORS LIGNE.
    // C'est ce qui rend la synchronisation sans conflit : un calque du serveur
    // pourrait avoir été modifié ailleurs pendant la coupure, et le rejeu
    // écraserait le travail d'un autre. Un calque neuf, jamais.
    if (this.offlineWriting()) {
      const current = this.sketchPrefs.active
      if (current && this.isLocalLayer(current) && this.sketchLayerEl(current)) return current
      const local = this.sketchLayerEls().map((el) => el.dataset.sketchLayer).filter((id) => this.isLocalLayer(id))
      if (local.length) { this.setSketchActive(local.at(-1)); return local.at(-1) }
      return this.createLocalSketchLayer()
    }

    const current = this.sketchPrefs.active
    if (current && this.sketchLayerEl(current)) return current
    const els = this.sketchLayerEls()
    if (els.length) {
      const id = els[els.length - 1].dataset.sketchLayer
      this.setSketchActive(id)
      return id
    }
    return this.createSketchLayer()
  }

  // Le premier trait CRÉE son calque : personne ne doit passer par un panneau
  // avant de pouvoir dessiner.
  async createSketchLayer() {
    try {
      const res = await fetch(this.sketchCreateUrlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
        },
        body: JSON.stringify({ concept_id: this.conceptIdValue })
      })
      if (!res.ok) { this.markError(); return null }
      const data = await res.json()
      await this.refreshLayers()
      this.setSketchActive(data.id)
      return String(data.id)
    } catch {
      // #751 — le réseau a lâché en plein geste, mode offline actif : le trait
      // ne se perd pas, il ouvre un calque local que la file rejouera.
      if (this.offline?.active && this.lib) return this.createLocalSketchLayer()
      this.markError()
      return null
    }
  }

  setActiveSketchLayer(event) {
    this.setSketchActive(event.currentTarget.dataset.layerId)
  }

  setSketchActive(id) {
    this.sketchPrefs.active = String(id)
    this.writeSketchPrefs()
    this.paintSketchPanel()
  }

  toggleSketchEye(event) {
    const id = event.currentTarget.dataset.layerId
    this.setSketchEye(id, !this.sketchEyeOpen(id))
  }

  setSketchEye(id, open) {
    this.sketchPrefs.eyes[String(id)] = open ? 1 : 0
    this.writeSketchPrefs()
    const el = this.sketchLayerEl(id)
    if (el) el.style.display = open ? "" : "none"
    this.paintSketchPanel()
  }

  sketchEyeOpen(id) {
    const v = this.sketchPrefs.eyes[String(id)]
    return v === undefined || v === 1
  }

  // ── La barre du crayon ────────────────────────────────────────────────
  sketchPickMode(event) {
    this.sketch.mode = event.currentTarget.dataset.mode
    this.writeSketchPrefs()
    this.paintSketchBar()
  }

  sketchPickColor(event) {
    this.sketch.color = event.currentTarget.dataset.color
    if (this.sketch.mode === "eraser") this.sketch.mode = "pen"
    this.writeSketchPrefs()
    this.paintSketchBar()
  }

  sketchPickSize(event) {
    this.sketch.size = Number(event.currentTarget.dataset.size)
    this.writeSketchPrefs()
    this.paintSketchBar()
  }

  paintSketchBar() {
    if (!this.hasSketchBarTarget) return
    this.sketchBarTarget.querySelectorAll("[data-mode]").forEach((b) => {
      const active = b.dataset.mode === this.sketch.mode
      b.classList.toggle("bg-brand-600", active)
      b.classList.toggle("text-white", active)
      b.classList.toggle("text-loam-500", !active)
    })
    this.sketchBarTarget.querySelectorAll("[data-color]").forEach((b) => {
      b.classList.toggle("ring-2", b.dataset.color === this.sketch.color)
    })
    this.sketchBarTarget.querySelectorAll("[data-size]").forEach((b) => {
      const active = Number(b.dataset.size) === this.sketch.size
      b.classList.toggle("bg-loam-100", active)
    })
  }

  // L'état du panneau (actif + yeux) arrive RENDU par le serveur (ISC-1214) ;
  // cette peinture-ci ne sert plus qu'après un geste, ou après un rafraîchissement
  // live de la liste des calques. L'état personnel ne vit plus dans le navigateur
  // (renversement d'ISC-554, #1192) : il suit l'utilisateur.
  paintSketchPanel() {
    this.element.querySelectorAll("[data-sketch-row]").forEach((row) => {
      const id = row.dataset.layerId
      const active = this.sketchPrefs.active === String(id)
      row.classList.toggle("bg-loam-50", active)
      const radio = row.querySelector("[data-sketch-active-dot]")
      if (radio) {
        radio.classList.toggle("bg-brand-600", active)
        radio.classList.toggle("border-brand-600", active)
        radio.classList.toggle("border-loam-300", !active)
      }
      const eye = row.querySelector("[data-sketch-eye]")
      if (eye) {
        const open = this.sketchEyeOpen(id)
        eye.classList.toggle("text-brand-600", open)
        eye.classList.toggle("text-loam-300", !open)
      }
    })
  }

  // ── Préférences personnelles (ISC-554, RENVERSÉ par #1192) ────────────
  //
  // ISC-554 rangeait ceci dans le `localStorage` et l'assumait : « un réglage
  // d'APPAREIL — l'iPad du terrain, pas le poste du bureau ». Michael dit
  // l'inverse le 2026-09-10 : « chaque utilisateur a ses préférences. Ces
  // réglages sont donc user scoped. » Le renversement est assumé et daté, et il
  // vaut pour les TROIS familles de calques de l'éditeur — pas seulement pour
  // celle qui a été signalée.
  //
  // L'état de départ arrive donc du serveur (`layerPrefs`), plus du navigateur ;
  // chaque geste repart au serveur par le magasin partagé. Le localStorage reste
  // en miroir pour le terrain sans réseau (ISC-1216) — et c'est le magasin qui
  // s'en occupe, pas ce contrôleur.
  loadSketchPrefs() {
    const servi = (this.layerPrefsValue || {}).sketch || {}
    // Hors ligne, le HTML peut sortir du cache du service worker : là, et là
    // seulement, le miroir local en sait plus que la page servie.
    const stored = navigator.onLine === false
      ? { ...servi, ...((this.prefs?.mirror() || {}).sketch || {}) }
      : servi
    this.sketchPrefs = { active: stored.active ? String(stored.active) : null, eyes: stored.eyes || {} }
    if (stored.color) this.sketch.color = stored.color
    if (stored.size) this.sketch.size = Number(stored.size)
  }

  writeSketchPrefs() {
    this.prefs?.merge({ sketch: {
      active: this.sketchPrefs.active, eyes: this.sketchPrefs.eyes,
      color: this.sketch.color, size: this.sketch.size
    } })
  }

  // ── ISC-607 : le plein écran (mode notes) ─────────────────────────────
  //
  // L'immersion masque le chrome, les onglets et le rail gauche — le canvas
  // prend tout, la bande basse (calques WalOnMap !) et les outils restent.
  // Le plein écran NAVIGATEUR est demandé en plus quand l'API le permet ;
  // son refus (iframe, iOS) laisse l'immersion CSS faire le travail seule.
  toggleImmersive() {
    this.immersive ? this.exitImmersive() : this.enterImmersive()
  }

  enterImmersive() {
    this.immersive = true
    // #1322 — la poignée du rail part avec le rail : laissée là, l'immersion
    // rendrait 28 px de moins que le plein écran qu'elle promet.
    this.immersiveHidden = [...this.element.querySelectorAll(
      ":scope > header, :scope > nav, [data-testid=reader-banner], [data-testid=waspa-layers], [data-testid=rail-expand]"
    )]
    this.immersiveHidden.forEach((el) => { el.style.display = "none" })
    this.element.classList.add("cn-immersive")
    this.paintImmersiveButton()
    if (this.element.requestFullscreen) this.element.requestFullscreen().catch(() => {})
  }

  exitImmersive() {
    this.immersive = false
    ;(this.immersiveHidden || []).forEach((el) => { el.style.display = "" })
    this.immersiveHidden = []
    this.element.classList.remove("cn-immersive")
    this.paintImmersiveButton()
    if (document.fullscreenElement && document.exitFullscreen) document.exitFullscreen().catch(() => {})
  }

  onFullscreenChange() {
    if (!document.fullscreenElement && this.immersive) this.exitImmersive()
  }

  paintImmersiveButton() {
    document.querySelectorAll("[data-testid=immersive-toggle]").forEach((b) => {
      b.querySelector("[data-immersive-off]")?.classList.toggle("hidden", this.immersive)
      b.querySelector("[data-immersive-on]")?.classList.toggle("hidden", !this.immersive)
    })
  }

  // ══ #751 — LE MODE OFFLINE (iPad) ═══════════════════════════════════════
  //
  // Trois choses, et pas une de plus : le PLAN sous les yeux sans réseau, le
  // CRAYON qui écrit dans des calques neufs, et la SYNCHRO au retour. Tout le
  // reste de l'éditeur s'efface — c'est ce qui rend la synchronisation sans
  // conflit : un calque né hors ligne est nouveau, rien d'existant ne peut être
  // écrasé par son rejeu.
  //
  // L'état « le mode est actif pour CE concept » vit dans le navigateur
  // (localStorage) : c'est un réglage d'APPAREIL — l'iPad du terrain est
  // pré-chargé, le poste du bureau n'a aucune raison de l'être — et le serveur
  // n'a rien à en savoir.
  //
  // #1192 — IL NE FAUT PLUS LIRE « comme les yeux des calques ». Les yeux, eux,
  // ont changé de camp le 2026-09-10 sur demande de Michael : ils sont devenus
  // une préférence d'UTILISATEUR (`ConceptioLayerPreferences`). La frontière
  // passe désormais entre CE QU'ON REGARDE — qui suit la personne d'un appareil
  // à l'autre — et CE QUI EST STOCKÉ SUR L'APPAREIL, qui ne peut pas la suivre.
  // Ce mode-ci est du second genre, et c'est la seule raison pour laquelle il
  // reste ici.

  OFFLINE_TILE_BUDGET = 240   // tuiles pré-chargées, du plus grossier au plus fin

  offlineKey() { return `cn-offline-${this.conceptIdValue}` }

  offlineText(key) { return (this.offlineTextsValue || {})[key] || "" }

  offlineSupported() {
    return this.hasOfflineButtonTarget && "serviceWorker" in navigator && "caches" in window && "indexedDB" in window
  }

  async setupOffline() {
    this.offline = { active: false, preloading: false, pending: 0 }
    if (!this.offlineSupported()) return

    this.lib = await import("conceptio_offline").catch(() => null)
    if (!this.lib) return

    this._swMessage = (data) => this.onOfflineMessage(data)
    this.offlineUnlisten = this.lib.OfflineWorker.listen(this._swMessage)
    // Poste partagé : on annonce QUI regarde, et le service worker jette les
    // caches de tout autre utilisateur avant même le premier pré-chargement.
    this.lib.OfflineWorker.send({ type: "offline:session", userId: this.userIdValue })

    this._online = () => this.syncOffline({ silent: false })
    this._offline = () => this.paintOfflineButton()
    window.addEventListener("online", this._online)
    window.addEventListener("offline", this._offline)

    if (localStorage.getItem(this.offlineKey()) === "1") this.enterOfflineFocus()
    await this.refreshOfflinePending()
    this.paintOfflineButton()
    // Une file non vide au montage : l'app se rouvre connectée après une
    // session de terrain. C'est le second déclencheur exigé par l'issue,
    // à côté de l'événement `online`.
    if (this.offline.pending && navigator.onLine) this.syncOffline({ silent: true })
  }

  teardownOffline() {
    this.offlineUnlisten?.()
    window.removeEventListener("online", this._online)
    window.removeEventListener("offline", this._offline)
  }

  async refreshOfflinePending() {
    if (!this.lib) return 0
    try {
      const rows = await this.lib.OfflineStore.pendingFor(this.conceptIdValue)
      this.offline.pending = rows.length
    } catch { this.offline.pending = 0 }
    return this.offline.pending
  }

  // ── Le bouton ───────────────────────────────────────────────────────────

  toggleOfflineMode() {
    this.offline?.active ? this.deactivateOffline() : this.activateOffline()
  }

  async activateOffline() {
    if (!this.lib) return
    const urls = this.offlineUrls()
    this.offline.preloading = true
    this.enterOfflineFocus()
    this.paintOfflineGauge({ done: 0, total: urls.length, failed: 0 })
    const sent = await this.lib.OfflineWorker.send({
      type: "offline:preload", userId: this.userIdValue, scope: `c${this.conceptIdValue}`, urls
    })
    if (!sent) {
      this.offline.preloading = false
      this.paintOfflineGauge(null)
      this.showToast(this.offlineText("unsupported"))
      return
    }
    // FILET : un pré-chargement qui ne rend jamais son verdict laisserait le
    // designer devant une jauge muette, sans savoir s'il peut partir. Passé ce
    // délai, on rend la main et on le dit — le mode reste actif, ce qui est en
    // cache est en cache.
    clearTimeout(this.offlinePreloadGuard)
    this.offlinePreloadGuard = setTimeout(() => {
      if (!this.offline.preloading) return
      this.offline.preloading = false
      this.showToast(this.offlineText("ready_unknown"))
      this.paintOfflineGauge(null)
    }, 60000)
  }

  async deactivateOffline() {
    // Sortir avec des écritures non synchronisées, c'est les perdre : on
    // refuse, on tente la synchro, et on le dit.
    await this.refreshOfflinePending()
    if (this.offline.pending) {
      this.showToast(this.offlineText("pending_blocks_exit").replace("%{count}", this.offline.pending))
      if (navigator.onLine) this.syncOffline({ silent: false })
      return
    }
    // L'ÉCRAN RÉPOND D'ABORD, LE MÉNAGE SUIT. Le purge passe par le service
    // worker, qui peut être lent ou absent ; un bouton qui ne dit rien tant que
    // le ménage n'est pas fini est un bouton qu'on reclique.
    this.exitOfflineFocus()
    this.showToast(this.offlineText("deactivated"))
    this.lib?.OfflineWorker.send({ type: "offline:purge", userId: this.userIdValue, scope: `c${this.conceptIdValue}` }).catch(() => {})
    this.lib?.OfflineStore.clearFor(this.conceptIdValue).catch(() => {})
  }

  onOfflineMessage(data) {
    if (data.type === "offline:progress" && data.scope === `c${this.conceptIdValue}`) {
      this.paintOfflineGauge(data)
    } else if (data.type === "offline:ready" && data.scope === `c${this.conceptIdValue}`) {
      this.offline.preloading = false
      const failed = (data.failed || []).length
      this.paintOfflineGauge({ ...data, failed, done: data.total })
      // L'échec partiel NE BLOQUE PAS : le mode reste actif, et on nomme ce
      // qui manquera (les tuiles WalOnMap, typiquement).
      this.showToast(failed
        ? this.offlineText("ready_partial").replace("%{failed}", failed).replace("%{total}", data.total)
        : this.offlineText("ready").replace("%{total}", data.total))
      setTimeout(() => this.paintOfflineGauge(null), failed ? 8000 : 4000)
    }
  }

  paintOfflineButton() {
    if (!this.hasOfflineButtonTarget) return
    const active = !!this.offline?.active
    const button = this.offlineButtonTarget
    button.dataset.offlineActive = active ? "1" : "0"
    button.classList.toggle("text-brand-700", active)
    button.classList.toggle("text-loam-500", !active)
    const label = active
      ? (navigator.onLine ? this.offlineText("button_on") : this.offlineText("button_on_no_network"))
      : this.offlineText("button_off")
    button.setAttribute("title", label)
    button.setAttribute("aria-label", label)
    const text = button.querySelector("[data-offline-label]")
    if (text) text.textContent = label
    // #1384 (ISC-1487) — au repos la pastille n'a plus de libellé : l'état se
    // lit à l'ICÔNE, barrée tant que le mode est éteint, pleine quand il est actif.
    button.querySelector("[data-offline-icon=off]")?.classList.toggle("hidden", active)
    button.querySelector("[data-offline-icon=on]")?.classList.toggle("hidden", !active)
    const badge = button.querySelector("[data-offline-pending]")
    if (badge) {
      badge.textContent = this.offline?.pending || ""
      badge.classList.toggle("hidden", !this.offline?.pending)
    }
  }

  // La jauge : `null` la referme. `done/total` la remplit ; `failed` la teinte.
  paintOfflineGauge(state) {
    if (!this.hasOfflineGaugeTarget) return
    this.offlineGaugeTarget.classList.toggle("hidden", !state)
    this.offlineGaugeTarget.classList.toggle("flex", !!state)
    if (!state) return
    const ratio = state.total ? Math.round((state.done / state.total) * 100) : 100
    if (this.hasOfflineGaugeBarTarget) this.offlineGaugeBarTarget.style.width = `${ratio}%`
    if (this.hasOfflineGaugeLabelTarget) {
      this.offlineGaugeLabelTarget.textContent = state.failed
        ? this.offlineText("gauge_partial").replace("%{done}", state.done).replace("%{total}", state.total).replace("%{failed}", state.failed)
        : this.offlineText("gauge").replace("%{done}", state.done).replace("%{total}", state.total)
    }
    this.offlineGaugeTarget.dataset.offlineDone = state.done
    this.offlineGaugeTarget.dataset.offlineTotal = state.total
    this.offlineGaugeTarget.dataset.offlineFailed = state.failed || 0
  }

  // ── Le mode focus ───────────────────────────────────────────────────────
  //
  // Ce qui RESTE : le plan, le zoom, la barre du crayon, le panneau des calques
  // de dessin, le bouton offline lui-même. Tout le reste s'efface — y compris
  // les outils qui écriraient une donnée qu'on ne saurait pas synchroniser.

  //
  // #1384 (ISC-1488) — « Paramètres de la vue » RESTE, décision de Michael du
  // 2026-09-26 : c'est là que vivent désormais les fonds de plan, et sur le
  // terrain on veut pouvoir passer de la vue d'automne à celle de l'été. Seules
  // ses sections qui ÉCRIVENT s'effacent — orientation, ajout, échelle, menu
  // ••• d'un fond — et chacune le déclare dans la vue par `data-offline-hide`.
  OFFLINE_TOOLS = ["select", "pan", "draw"]
  OFFLINE_HIDDEN = ":scope > header, :scope > nav, [data-testid=reader-banner], [data-testid=waspa-layers]," +
    " [data-testid=selection-panel], [data-testid=annotations-button], [data-testid=data-layers-panel]," +
    " [data-testid=save-version-button], [data-offline-hide]"

  enterOfflineFocus() {
    this.offline.active = true
    localStorage.setItem(this.offlineKey(), "1")
    this.offlineHidden = [...this.element.querySelectorAll(this.OFFLINE_HIDDEN)]
    this.offlineHidden.forEach((el) => { el.style.display = "none" })
    this.toolButtonTargets.forEach((b) => {
      b.classList.toggle("hidden", !this.OFFLINE_TOOLS.includes(b.dataset.tool))
    })
    this.element.classList.add("cn-offline")
    if (!this.OFFLINE_TOOLS.includes(this.tool)) this.setTool(null, "draw")
    // Les calques WalOnMap passent sur le relais same-origin : c'est LUI qui
    // est en cache (motif complet dans `ConceptGeoLayersController`).
    this.swapGeoLayers(true)
    this.paintOfflineButton()
  }

  exitOfflineFocus() {
    this.offline.active = false
    localStorage.removeItem(this.offlineKey())
    ;(this.offlineHidden || []).forEach((el) => { el.style.display = "" })
    this.offlineHidden = []
    this.toolButtonTargets.forEach((b) => b.classList.remove("hidden"))
    this.element.classList.remove("cn-offline")
    this.swapGeoLayers(false)
    this.paintOfflineGauge(null)
    this.paintOfflineButton()
  }

  // `data-offline-src` porte l'URL du relais ; `href` garde celle du
  // Géoportail. En ligne, RIEN ne change — c'est la garantie de non-régression.
  swapGeoLayers(toProxy) {
    this.element.querySelectorAll("image[data-geo-image][data-offline-src]").forEach((img) => {
      const direct = img.dataset.directSrc || img.getAttribute("href")
      if (!img.dataset.directSrc) img.dataset.directSrc = direct
      img.setAttribute("href", toProxy ? img.dataset.offlineSrc : img.dataset.directSrc)
    })
  }

  // ── Ce qu'on met en cache ───────────────────────────────────────────────

  offlineUrls() {
    const urls = [window.location.pathname, window.location.href, "/manifest", "/my-semisto-192.png"]

    // Les bundles importmap : la carte elle-même les nomme tous, empreinte
    // comprise. On ne recopie donc AUCUNE liste d'assets à la main — elle
    // divergerait au premier ajout de dépendance.
    const map = document.querySelector('script[type="importmap"]')
    if (map) {
      try { Object.values(JSON.parse(map.textContent).imports || {}).forEach((u) => urls.push(u)) } catch { /* carte illisible */ }
    }
    document.querySelectorAll('link[rel="modulepreload"], link[rel="stylesheet"], script[src]').forEach((el) => {
      urls.push(el.getAttribute("href") || el.getAttribute("src"))
    })

    // Le fond de plan : la variante servie ET la variante fine du zoom.
    if (this.hasBackgroundImageTarget) {
      urls.push(this.backgroundImageTarget.getAttribute("href"))
      urls.push(this.backgroundImageTarget.dataset.detailSrc)
    }
    // #1384 (ISC-1488) — et la variante servie de CHACUN des autres fonds : le
    // panneau « Paramètres de la vue » reste ouvert hors ligne pour choisir son
    // fond, et un choix qui tomberait sur une image absente du cache ne serait
    // pas un choix. La variante fine et les tuiles restent celles du fond actif.
    this.backgroundRows().forEach((row) => urls.push(row.dataset.displaySrc))
    urls.push(...this.offlineTileUrls())

    // Les calques WalOnMap ACTUELLEMENT actifs, via le relais.
    this.element.querySelectorAll("image[data-geo-image][data-offline-src]").forEach((img) => {
      const visible = img.getAttribute("display") !== "none" && parseFloat(img.style.opacity || "1") > 0
      if (visible) urls.push(img.dataset.offlineSrc)
    })

    // Same-origin uniquement : le Cache API du service worker ne range que ce
    // qu'il peut relire avec un vrai code HTTP (cf. la décision opaque/relais).
    const keep = (u) => typeof u === "string" && u.length > 0 &&
      (u.startsWith("/") || u.startsWith(`${window.location.origin}/`))
    return [...new Set(urls.filter(keep))]
  }

  // Les tuiles, DU PLUS GROSSIER AU PLUS FIN, sous un plafond. Une pyramide
  // complète, c'est des milliers de tuiles et un quota d'iPad qui saute ; les
  // niveaux grossiers rendent le plan entier, les fins ne servent qu'au zoom
  // profond. On s'arrête au niveau qui ferait déborder le budget, et la jauge
  // dit combien on a pris.
  offlineTileUrls() {
    if (!this.hasTileLayerTarget) return []
    const geo = this.tileGeometry()
    if (!geo || !geo.urlTemplate) return []
    const urls = []
    for (let level = geo.levels - 1; level >= 0; level--) {
      const cols = Math.ceil(this.levelSize(geo.W, level) / geo.T)
      const rows = Math.ceil(this.levelSize(geo.H, level) / geo.T)
      if (urls.length + cols * rows > this.OFFLINE_TILE_BUDGET) break
      for (let ty = 0; ty < rows; ty++) {
        for (let tx = 0; tx < cols; tx++) {
          urls.push(geo.urlTemplate.replace("{level}", level).replace("{tx}", tx).replace("{ty}", ty))
        }
      }
    }
    return urls
  }

  // ── L'écriture hors ligne ───────────────────────────────────────────────

  offlineWriting() { return !!this.offline?.active && !navigator.onLine }

  isLocalLayer(id) { return String(id).startsWith("local-") }

  hasLocalSketchLayers() {
    return this.sketchLayerEls().some((el) => this.isLocalLayer(el.dataset.sketchLayer))
  }

  // Un calque né hors ligne : un `<g>` dans la scène et une ligne au panneau,
  // exactement comme ceux du serveur — SAUF `data-url`, qu'il n'a pas encore.
  createLocalSketchLayer() {
    const uid = (crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`)
    const localId = `local-${uid}`
    const host = this.worldTarget.querySelector('[data-layer="sketch"]')
    if (!host) return null
    const g = document.createElementNS("http://www.w3.org/2000/svg", "g")
    g.setAttribute("data-sketch-layer", localId)
    g.setAttribute("data-client-uid", uid)
    g.setAttribute("data-strokes", "[]")
    g.setAttribute("data-testid", `sketch-layer-${localId}`)
    host.appendChild(g)
    this.sketchLocal.set(localId, [])
    this.addLocalSketchRow(localId)
    this.setSketchActive(localId)
    this.lib?.OfflineStore.record({
      conceptId: this.conceptIdValue, localId, clientUid: uid,
      name: this.offlineText("layer_name"), strokes: [], pendingCreate: true, dirty: true
    }).then(() => { this.refreshOfflinePending().then(() => this.paintOfflineButton()) })
    this.showToast(this.offlineText("layer_created"))
    return localId
  }

  // La ligne du panneau pour un calque né hors ligne. Elle porte les MÊMES
  // crochets que celles du serveur (`data-sketch-row`, l'œil, la pastille), et
  // une pastille « hors ligne » de moins : renommer et supprimer sont des
  // gestes serveur, qui n'ont pas lieu d'être avant la synchro.
  addLocalSketchRow(localId) {
    const panel = this.element.querySelector("[data-sketch-panel]")
    if (!panel) return
    panel.querySelector("[data-testid=sketch-empty]")?.remove()
    const row = document.createElement("div")
    row.className = "flex items-center gap-2 rounded-lg px-2 py-1.5"
    row.dataset.sketchRow = ""
    row.dataset.layerId = localId
    row.dataset.testid = `sketch-row-${localId}`
    row.innerHTML =
      `<button type="button" data-action="concept-canvas#setActiveSketchLayer" data-layer-id="${localId}" ` +
      `data-testid="sketch-activate-${localId}" class="flex h-5 w-5 flex-none items-center justify-center">` +
      `<span data-sketch-active-dot class="h-3 w-3 rounded-full border-2 border-loam-300 transition"></span></button>` +
      `<span class="min-w-0 flex-1 truncate text-xs font-semibold text-loam-700">${this.offlineText("layer_name")}</span>` +
      `<span class="flex-none rounded bg-amber-100 px-1.5 py-0.5 text-xs font-bold text-amber-700" ` +
      `data-testid="sketch-unsynced-${localId}">${this.offlineText("unsynced")}</span>` +
      `<button type="button" data-action="concept-canvas#toggleSketchEye" data-layer-id="${localId}" data-sketch-eye ` +
      `data-testid="sketch-eye-${localId}" class="text-brand-600 transition hover:text-brand-800">` +
      `<svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">` +
      `<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7-10-7-10-7Z"/><circle cx="12" cy="12" r="3"/></svg></button>`
    panel.prepend(row)
    this.paintSketchPanel()
  }

  // Miroir IndexedDB d'un calque. N'écrit QUE lorsque le mode offline est
  // actif : hors mode, le chemin d'enregistrement est celui d'hier, à l'octet.
  mirrorSketchOffline(layerId, strokes, { dirty = true } = {}) {
    if (!this.offline?.active || !this.lib) return
    const el = this.sketchLayerEl(layerId)
    const local = this.isLocalLayer(layerId)
    this.lib.OfflineStore.record({
      conceptId: this.conceptIdValue,
      localId: String(layerId),
      clientUid: el?.dataset?.clientUid || null,
      serverId: local ? null : String(layerId),
      name: local ? this.offlineText("layer_name") : null,
      strokes, pendingCreate: local, dirty
    }).then(() => this.refreshOfflinePending()).then(() => this.paintOfflineButton())
      .catch(() => {})
  }

  // ── La synchronisation ──────────────────────────────────────────────────

  async syncOffline({ silent = true } = {}) {
    if (!this.lib || this.offline?.syncing) return
    if (!(await this.refreshOfflinePending())) { this.paintOfflineButton(); return }

    this.offline.syncing = true
    if (!silent) this.showToast(this.offlineText("syncing"))
    let report
    try {
      report = await this.lib.replayOffline({
        conceptId: this.conceptIdValue,
        createUrl: this.sketchCreateUrlValue,
        updateUrlFor: (id) => `${this.sketchCreateUrlValue}/${id}`
      })
    } finally {
      this.offline.syncing = false
    }

    // Réconciliation des identifiants : le `<g>` local devient le calque
    // serveur, sans que le dessin sous les yeux ne bouge.
    Object.entries(report.mapping || {}).forEach(([localId, serverId]) => this.adoptServerLayer(localId, serverId))

    await this.refreshOfflinePending()
    this.paintOfflineButton()
    if (report.failed.length) {
      this.showToast(this.offlineText("sync_failed").replace("%{count}", report.failed.length))
    } else if (report.synced) {
      this.showToast(this.offlineText("synced").replace("%{count}", report.synced))
      // Les calques synchronisés sont désormais la vérité du serveur : on les
      // relit plutôt que de bricoler le panneau à la main.
      this.refreshLayers()
    }
  }

  adoptServerLayer(localId, serverId) {
    const el = this.sketchLayerEl(localId)
    if (el) {
      el.setAttribute("data-sketch-layer", String(serverId))
      el.setAttribute("data-url", `${this.sketchCreateUrlValue}/${serverId}`)
      el.setAttribute("data-testid", `sketch-layer-${serverId}`)
    }
    if (this.sketchLocal.has(localId)) {
      this.sketchLocal.set(String(serverId), this.sketchLocal.get(localId))
      this.sketchLocal.delete(localId)
    }
    if (String(this.sketchPrefs.active) === String(localId)) this.setSketchActive(serverId)
    // Un enregistrement débouncé peut être EN VOL sur l'ancien identifiant : il
    // ne trouverait plus son `<g>` et le trait se perdrait sans un mot. On le
    // re-programme sur l'identifiant serveur.
    const pending = this.sketchSaveTimers.get(String(localId))
    if (pending !== undefined) {
      clearTimeout(pending)
      this.sketchSaveTimers.delete(String(localId))
      this.scheduleSketchSave(serverId)
    }
    this.lib?.OfflineStore.remove(this.conceptIdValue, localId).catch(() => {})
  }
}
