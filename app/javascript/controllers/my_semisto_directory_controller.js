import { Controller } from "@hotwired/stimulus"

// Annuaire My Semisto (ISC-276/277) — un seul contrôleur pour :
//   • le toggle Liste / Carte (bascule sans rechargement) ;
//   • la recherche CLIENT (nom / ville / compétences / bio des cartes rendues) ;
//   • le FILTRE PAR COMPÉTENCE (clic sur un tag de carte/fiche ou une compétence
//     populaire → n'affiche que les membres qui la portent ; combinable ET avec
//     la recherche texte ; la carte Leaflet se filtre AUSSI) ;
//   • la carte Leaflet par commune + son panneau (import DYNAMIQUE → aucun
//     coût sur les autres écrans).
//
// Piège Turbo documenté (plan §7) : Leaflet doit être détruit à disconnect() —
// sinon un cache back-nav réinjecte un conteneur déjà initialisé (« Map container
// is already initialized »). D'où le teardown explicite `map.remove()`.
export default class extends Controller {
  static targets = [
    "listPanel", "mapPanel", "listBtn", "mapBtn",
    "search", "card", "group", "noResults",
    "skillButton", "activeFilter", "activeFilterName", "mapBadge",
    "mapCanvas", "mapData", "placePanel"
  ]
  static values = {
    center: { type: Array, default: [50.35, 4.85] },
    zoom: { type: Number, default: 8 },
    tiles: String,
    attribution: String,
    noResultsTemplate: String,
    noResultsSkillTemplate: String,
    removeFilterTemplate: String,
    mapBadgeOne: String,
    mapBadgeOther: String,
    me: { type: Array, default: [] },
    meId: Number,
    mePlace: String,
    labels: { type: Object, default: {} }
  }

  connect() {
    // Compétence active courante (forme normalisée) + son libellé lisible.
    this.activeSkill = null
    this.activeSkillLabel = null
  }

  disconnect() {
    if (this.map) {
      this.map.remove()
      this.map = null
    }
  }

  // ── Toggle Liste / Carte ─────────────────────────────────────────────────
  showList() { this.activate(false) }
  showMap() { this.activate(true) }

  activate(isMap) {
    this.listPanelTarget.classList.toggle("hidden", isMap)
    this.mapPanelTarget.classList.toggle("hidden", !isMap)
    this.listBtnTarget.classList.toggle("is-active", !isMap)
    this.mapBtnTarget.classList.toggle("is-active", isMap)
    this.listBtnTarget.setAttribute("aria-pressed", String(!isMap))
    this.mapBtnTarget.setAttribute("aria-pressed", String(isMap))
    if (isMap) this.revealMap()
  }

  // ── Filtres (recherche texte ET compétence) ──────────────────────────────
  // Conservé pour la compat de l'action `input->…#filter` du champ recherche.
  filter() { this.applyFilters() }

  // Clic sur un tag de compétence (carte / fiche) ou une compétence populaire.
  // Re-cliquer la compétence active la retire (toggle).
  toggleSkill(event) {
    event.preventDefault()
    event.stopPropagation()
    const btn = event.currentTarget
    const skill = this.normalize(btn.dataset.skill)
    if (!skill) return

    if (this.activeSkill === skill) {
      this.clearSkill()
      return
    }

    this.activeSkill = skill
    this.activeSkillLabel = (btn.querySelector("span")?.textContent || skill).trim()
    // Si le clic vient d'un tag de la fiche modale, on ferme la fiche pour
    // révéler la liste filtrée derrière.
    this.element.querySelector("dialog[open]")?.close()
    this.applyFilters()
    this.syncSkillUI()
  }

  clearSkill() {
    this.activeSkill = null
    this.activeSkillLabel = null
    this.applyFilters()
    this.syncSkillUI()
  }

  // Synchronise l'état pressé de TOUS les boutons de compétence (tags des cartes,
  // tags de la fiche, chips populaires) + la pastille « filtre actif » retirable.
  syncSkillUI() {
    this.skillButtonTargets.forEach((b) => {
      const on = !!this.activeSkill && this.normalize(b.dataset.skill) === this.activeSkill
      b.setAttribute("aria-pressed", String(on))
      b.classList.toggle("is-active", on)
    })

    if (!this.hasActiveFilterTarget) return
    if (this.activeSkill) {
      if (this.hasActiveFilterNameTarget) this.activeFilterNameTarget.textContent = this.activeSkillLabel
      const clear = this.activeFilterTarget.querySelector("[data-testid='dir-filter-clear']")
      if (clear && this.hasRemoveFilterTemplateValue) {
        clear.setAttribute("aria-label", this.removeFilterTemplateValue.replace("{skill}", this.activeSkillLabel))
      }
      this.activeFilterTarget.hidden = false
    } else {
      this.activeFilterTarget.hidden = true
    }
  }

  applyFilters() {
    const raw = this.hasSearchTarget ? this.searchTarget.value.trim() : ""
    const q = raw.toLowerCase()
    const skill = this.activeSkill
    let visible = 0

    this.cardTargets.forEach((card) => {
      const textMatch = q === "" || (card.dataset.search || "").includes(q)
      const skillMatch = !skill || this.cardSkills(card).includes(skill)
      const match = textMatch && skillMatch
      card.classList.toggle("hidden", !match)
      if (match) visible++
    })

    this.groupTargets.forEach((group) => {
      const any = group.querySelector("[data-my-semisto-directory-target='card']:not(.hidden)")
      group.classList.toggle("hidden", !any)
    })

    this.updateNoResults(visible, raw, skill)
    this.filterMap()
  }

  cardSkills(card) {
    try {
      return JSON.parse(card.dataset.skills || "[]")
    } catch {
      return []
    }
  }

  updateNoResults(visible, raw, skill) {
    if (!this.hasNoResultsTarget) return
    const show = visible === 0 && (raw !== "" || !!skill)
    this.noResultsTarget.classList.toggle("hidden", !show)
    if (!show) return

    // La recherche texte prime dans le message ; à défaut, on cible la compétence.
    if (raw !== "") {
      this.noResultsTarget.textContent = this.noResultsTemplateValue.replace("{q}", raw)
    } else {
      this.noResultsTarget.textContent =
        (this.noResultsSkillTemplateValue || "").replace("{skill}", this.activeSkillLabel || skill)
    }
  }

  // ── Carte Leaflet (lazy) ─────────────────────────────────────────────────
  // 2026-11-04 — une pastille par COMMUNE (visages empilés + « Namur · 31 »),
  // jamais l'adresse. À côté, le panneau : la commune choisie, sinon « Près de
  // chez toi » (distance depuis la commune du membre), sinon la liste des
  // communes. Recherche texte et compétence filtrent la carte comme la liste.
  async revealMap() {
    if (!this.map) await this.buildMap()
    if (this.map) {
      this.map.invalidateSize()
      this.filterMap() // applique les filtres courants + recadre.
    }
  }

  async buildMap() {
    const data = JSON.parse((this.hasMapDataTarget && this.mapDataTarget.textContent) || "[]")
    const L = await import("leaflet")
    this.L = L

    this.map = L.map(this.mapCanvasTarget, { zoomControl: false, scrollWheelZoom: false })
      .setView(this.centerValue, this.zoomValue)
    L.control.zoom({ position: "bottomright" }).addTo(this.map)
    L.tileLayer(this.tilesValue, {
      attribution: this.attributionValue,
      maxZoom: 19
    }).addTo(this.map)

    this.people = data.map((m) => ({
      ...m,
      skills: (m.skills || []).map((s) => this.normalize(s)),
      key: this.placeKey(m),
      km: this.distance(m)
    }))
    this.placesLayer = L.layerGroup().addTo(this.map)
    this.selectedPlace = null
    // À chaque zoom, les communes trop proches à l'écran se regroupent.
    this.map.on("zoomend", () => this.drawPins())
  }

  // Les membres visibles avec les filtres courants (texte ET compétence).
  visiblePeople() {
    const q = this.hasSearchTarget ? this.searchTarget.value.trim().toLowerCase() : ""
    const skill = this.activeSkill
    return (this.people || []).filter((m) =>
      (q === "" || (m.search || "").includes(q)) && (!skill || m.skills.includes(skill)))
  }

  // Regroupe par commune : même nom (casse et accents ignorés), sinon mêmes
  // coordonnées arrondies. La pastille se pose au centre des membres.
  groupPlaces(people) {
    const groups = new Map()
    people.forEach((m) => {
      if (!groups.has(m.key)) groups.set(m.key, { key: m.key, label: m.place || m.city, people: [] })
      groups.get(m.key).people.push(m)
    })
    return [...groups.values()].map((g) => ({
      ...g,
      lat: g.people.reduce((t, m) => t + m.lat, 0) / g.people.length,
      lng: g.people.reduce((t, m) => t + m.lng, 0) / g.people.length,
      mine: g.people.some((m) => m.id === this.meIdValue)
    }))
  }

  filterMap() {
    if (!this.map || !this.people) return
    const people = this.visiblePeople()
    this.places = this.groupPlaces(people)
    if (this.selectedPlace && !this.places.some((g) => g.key === this.selectedPlace)) this.selectedPlace = null

    this.drawPins()

    if (this.hasMapBadgeTarget) {
      const tpl = people.length <= 1 ? this.mapBadgeOneValue : this.mapBadgeOtherValue
      if (tpl) this.mapBadgeTarget.textContent = tpl.replace("{count}", String(people.length))
    }

    this.renderPanel()
    this.fitBounds()
  }

  // Une pastille par commune ; deux communes qui se chevaucheraient à l'écran
  // (une pastille fait environ 86 × 52 px) partagent une pastille « Namur +2 »,
  // qu'un clic ouvre en zoomant. La commune du membre passe en premier, puis
  // les plus peuplées.
  drawPins() {
    if (!this.places) return
    const clusters = []
    const byCount = [...this.places].sort((a, b) =>
      (b.mine - a.mine) || b.people.length - a.people.length || a.label.localeCompare(b.label))
    byCount.forEach((g) => {
      const pt = this.map.latLngToLayerPoint([g.lat, g.lng])
      const near = clusters.find((c) => Math.abs(c.pt.x - pt.x) < 86 && Math.abs(c.pt.y - pt.y) < 52)
      if (near) near.places.push(g)
      else clusters.push({ pt, places: [g] })
    })

    this.placesLayer.clearLayers()
    this.markers = clusters.map((c) => {
      const lead = c.places[0]
      const many = c.places.length > 1
      const icon = this.L.divIcon({ className: "dm-pin", html: many ? this.clusterHtml(c) : this.placeHtml(lead), iconSize: [0, 0], iconAnchor: [0, 0] })
      const marker = this.L.marker([lead.lat, lead.lng], { icon, keyboard: true, title: many ? this.clusterTitle(c) : this.placeTitle(lead), riseOnHover: true })
      const open = () => (many ? this.zoomTo(c.places) : this.selectPlace(lead.key))
      marker.on("click", open)
      marker.on("keypress", (e) => { if (e.originalEvent?.key === "Enter") open() })
      marker.placeKey = many ? null : lead.key
      marker.addTo(this.placesLayer)
      return marker
    })
  }

  zoomTo(places) {
    const bounds = this.L.latLngBounds(places.map((g) => [g.lat, g.lng]))
    // Une marge à la mesure de la carte : 90 px sur un écran large, bien moins
    // sur un téléphone, où une marge fixe ferait reculer le zoom d'un cran.
    const pad = Math.round(Math.min(90, this.mapCanvasTarget.clientWidth * 0.12))
    this.map.fitBounds(bounds, { padding: [pad, pad], maxZoom: 13 })
  }

  fitBounds() {
    if (!this.places || this.places.length === 0) return
    // Sur un téléphone, toute la Wallonie tiendrait en une seule pastille : la
    // carte s'ouvre sur la commune du membre, s'il y a du monde autour.
    if (this.meValue.length === 2 && this.mapCanvasTarget.clientWidth < 600 &&
        this.places.some((g) => g.people.some((m) => m.km != null && m.km < 40))) {
      this.map.setView(this.meValue, 10)
      return
    }
    if (this.places.length === 1) this.map.setView([this.places[0].lat, this.places[0].lng], 11)
    else this.zoomTo(this.places)
  }

  selectPlace(key) {
    this.selectedPlace = this.selectedPlace === key ? null : key
    this.refreshPins()
    this.renderPanel()
    const g = this.places.find((p) => p.key === this.selectedPlace)
    if (g) this.map.panTo([g.lat, g.lng])
  }

  clearPlace() {
    this.selectedPlace = null
    this.refreshPins()
    this.renderPanel()
    this.fitBounds()
  }

  refreshPins() {
    (this.markers || []).forEach((marker) => {
      marker.getElement()?.querySelector(".dm-place")?.classList.toggle("is-active", !!marker.placeKey && marker.placeKey === this.selectedPlace)
    })
  }

  // ── Le panneau ───────────────────────────────────────────────────────────
  renderPanel() {
    if (!this.hasPlacePanelTarget) return
    const t = this.labelsValue || {}
    const g = this.places.find((p) => p.key === this.selectedPlace)
    let html

    if (g) {
      const people = [...g.people].sort((a, b) => (a.km ?? 0) - (b.km ?? 0) || a.name.localeCompare(b.name))
      html = this.panelHead(g.label, this.membersLabel(g.people.length)) +
        `<div class="dm-rows">${people.map((m) => this.rowHtml(m, false)).join("")}</div>` +
        `<button type="button" class="dm-back" data-action="my-semisto-directory#clearPlace">${this.esc(this.meValue.length === 2 ? t.back_near : t.back)}</button>`
    } else if (this.meValue.length === 2) {
      const near = this.visiblePeople().filter((m) => m.id !== this.meIdValue).sort((a, b) => a.km - b.km).slice(0, 6)
      const sub = this.mePlaceValue ? (t.near_sub || "").replace("{place}", this.mePlaceValue) : t.near_sub_plain
      html = this.panelHead(t.near_title, sub) +
        (near.length ? `<div class="dm-rows">${near.map((m) => this.rowHtml(m, true)).join("")}</div>` : this.nobodyHtml())
    } else {
      const places = [...this.places].sort((a, b) => b.people.length - a.people.length || a.label.localeCompare(b.label))
      html = this.panelHead(t.communes_title, t.communes_sub) +
        (places.length
          ? `<div class="dm-communes">${places.map((p) =>
            `<button type="button" class="dm-commune" data-action="my-semisto-directory#pickPlace" data-key="${this.esc(p.key)}">
              <span>${this.esc(p.label)}</span><b>${p.people.length}</b></button>`).join("")}</div>`
          : this.nobodyHtml())
    }
    this.placePanelTarget.innerHTML = html
  }

  pickPlace(event) { this.selectPlace(event.currentTarget.dataset.key) }

  panelHead(title, sub) {
    return `<h2 class="dm-panel__title">${this.esc(title)}</h2>${sub ? `<p class="dm-panel__sub">${this.esc(sub)}</p>` : ""}`
  }

  nobodyHtml() { return `<p class="dm-panel__none">${this.esc(this.labelsValue.nobody)}</p>` }

  membersLabel(count) {
    const t = this.labelsValue
    return (count <= 1 ? t.members_one : t.members_other).replace("{count}", String(count))
  }

  rowHtml(m, withDistance) {
    const t = this.labelsValue
    let side = ""
    if (m.id === this.meIdValue) side = t.you
    else if (withDistance && m.km != null) side = m.km < 1 ? t.here : t.km.replace("{km}", String(Math.round(m.km)))
    const tags = (m.tags || []).slice(0, 2).join(", ")
    return `<a href="${this.esc(m.href)}" data-turbo-frame="ms-directory-modal" class="dm-row link-plain" data-testid="dir-map-row">
      ${this.faceHtml(m, "dm-row__face")}
      <span class="dm-row__text"><b>${this.esc(m.name)}</b>${tags ? `<small>${this.esc(tags)}</small>` : ""}</span>
      ${side ? `<span class="dm-row__km">${this.esc(side)}</span>` : ""}
    </a>`
  }

  // ── Rendu des pastilles ──────────────────────────────────────────────────
  placeHtml(g) {
    const faces = g.people.slice(0, 3).map((m) => this.faceHtml(m, "dm-face")).join("")
    const classes = ["dm-place", g.key === this.selectedPlace ? "is-active" : "", g.mine ? "is-mine" : ""].join(" ")
    return `<span class="${classes}" data-testid="dir-map-place">
      <span class="dm-faces">${faces}</span>
      <span class="dm-place__label">${this.esc(g.label)}<i>·</i>${g.people.length}</span>
    </span>`
  }

  placeTitle(g) { return `${g.label}, ${this.membersLabel(g.people.length)}` }

  clusterHtml(c) {
    const people = c.places.flatMap((g) => g.people)
    const faces = people.slice(0, 3).map((m) => this.faceHtml(m, "dm-face")).join("")
    const mine = c.places.some((g) => g.mine) ? "is-mine" : ""
    return `<span class="dm-place dm-place--cluster ${mine}" data-testid="dir-map-place">
      <span class="dm-faces">${faces}</span>
      <span class="dm-place__label">${this.esc(c.places[0].label)} <em>+${c.places.length - 1}</em><i>·</i>${people.length}</span>
    </span>`
  }

  clusterTitle(c) {
    const count = c.places.reduce((t, g) => t + g.people.length, 0)
    const others = c.places.length - 1
    const tpl = others === 1 ? this.labelsValue.cluster_title_one : this.labelsValue.cluster_title_other
    return (tpl || "")
      .replace("{place}", c.places[0].label)
      .replace("{others}", String(others))
      .replace("{members}", this.membersLabel(count))
  }

  faceHtml(m, css) {
    return m.avatar
      ? `<img src="${this.esc(m.avatar)}" class="${css}" alt="" loading="lazy">`
      : `<span class="${css}" style="background:${this.esc(m.color)}">${this.esc(m.initials)}</span>`
  }

  placeKey(m) {
    const name = String(m.place || "").normalize("NFD").replace(/[̀-ͯ]/g, "").trim().toLowerCase()
    return name || `${m.lat.toFixed(2)},${m.lng.toFixed(2)}`
  }

  // Distance à vol d'oiseau depuis la commune du membre connecté, en km.
  distance(m) {
    if (this.meValue.length !== 2) return null
    const [lat1, lng1] = this.meValue
    const rad = (d) => (d * Math.PI) / 180
    const dLat = rad(m.lat - lat1)
    const dLng = rad(m.lng - lng1)
    const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(m.lat)) * Math.sin(dLng / 2) ** 2
    return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))
  }

  normalize(value) {
    return String(value ?? "").trim().toLowerCase()
  }

  esc(value) {
    return String(value ?? "").replace(/[&<>"']/g, (c) => (
      { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]
    ))
  }
}
