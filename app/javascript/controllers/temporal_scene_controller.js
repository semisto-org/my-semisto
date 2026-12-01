import { Controller } from "@hotwired/stimulus"

// 7b.4-V1.x T6 (ISC-525→527) — la lecture du jardin dans le temps.
//
// Ce contrôleur NE MODÉLISE RIEN : tous les nombres affichés (couvert, %, états,
// jalons) sont précalculés par `TemporalScene` côté serveur, image par image, et
// arrivent en tableaux indexés par la position du curseur. Il ne calcule qu'une
// chose — le RAYON d'un disque de canopée — parce que c'est de la géométrie
// d'affichage, pas du modèle. Sans cette règle, le modèle de croissance vivrait
// en double et les deux copies divergeraient au premier ajustement.
export default class extends Controller {
  static targets = ["plan", "canopyLayer", "labelLayer", "profileLayer", "globalCover",
                    "yearLabel", "slider", "playButton", "productionCounter",
                    "fillBar", "fillValue", "fillTitle", "insight", "milestone", "milestoneCheck",
                    "reliefLayer", "volumeLayer"]
  static values = { payload: Object, mode: String }

  connect() {
    // Le curseur démarre à l'année 1, comme le prototype — l'année 0 reste
    // atteignable (le jardin qu'on vient de planter), elle n'est juste pas
    // l'image d'ouverture.
    // ISC-534 — si le jardin est planté, on ouvre sur SON année, pas sur
    // l'année 1 théorique : la simulation rejoint le réel.
    const reelle = this.payloadValue.current_year
    this.firstFrame = Math.round((reelle ?? 1) / this.payloadValue.step)
    this.frame = this.firstFrame
    this.playing = false
    this.buildCanopies()
    this.buildProfile()
    this.buildRelief()
    this.render()
  }

  disconnect() { this.stop() }

  // ── Lecture ───────────────────────────────────────────────────────────────
  toggle() { this.playing ? this.stop() : this.start() }

  start() {
    this.playing = true
    this.playButtonTarget.textContent = this.playButtonTarget.dataset.pauseLabel || "❚❚"
    this.timer = setInterval(() => {
      this.frame += 1
      if (this.frame >= this.payloadValue.frames.length) { this.frame = this.firstFrame }
      this.sliderTarget.value = this.frame
      this.render()
    }, 90)
  }

  stop() {
    this.playing = false
    if (this.timer) clearInterval(this.timer)
    if (this.hasPlayButtonTarget) this.playButtonTarget.textContent = this.playButtonTarget.dataset.playLabel || "▶"
  }

  rewind() { this.stop(); this.frame = this.firstFrame; this.sliderTarget.value = this.frame; this.render() }

  scrub() { this.stop(); this.frame = Number(this.sliderTarget.value); this.render() }

  // Un jalon cliqué saute à SON année : la frise est une navigation, pas un décor.
  jump(event) {
    this.stop()
    const year = Number(event.currentTarget.dataset.year)
    this.frame = Math.min(Math.round(year / this.payloadValue.step), this.payloadValue.frames.length - 1)
    this.sliderTarget.value = this.frame
    this.render()
  }

  // ── Construction (une fois) ───────────────────────────────────────────────
  buildCanopies() {
    const svg = "http://www.w3.org/2000/svg"
    this.canopyLayerTarget.innerHTML = ""
    this.payloadValue.markers.forEach((m) => {
      const c = document.createElementNS(svg, "circle")
      c.setAttribute("cx", m.x * 1000)
      c.setAttribute("cy", m.y * 620)
      c.setAttribute("r", 0)
      c.setAttribute("fill", `var(--color-strata-${m.strata.replace(/_/g, "-")})`)
      this.canopyLayerTarget.appendChild(c)
    })
  }

  buildProfile() {
    const svg = "http://www.w3.org/2000/svg"
    this.profileLayerTarget.innerHTML = ""
    this.profileShapes = []
    const max = this.payloadValue.max_height_m
    // Une silhouette par specimen porteur de hauteur, répartie sur la largeur.
    const specimens = this.payloadValue.profile || []
    specimens.forEach((s, i) => {
      const x = 90 + (i + 0.5) * (880 / Math.max(specimens.length, 1))
      const g = document.createElementNS(svg, "g")
      const shape = document.createElementNS(svg, "ellipse")
      shape.setAttribute("cx", x)
      shape.setAttribute("fill", `var(--color-strata-${s.strata.replace(/_/g, "-")})`)
      shape.setAttribute("fill-opacity", "0.55")
      const label = document.createElementNS(svg, "text")
      label.setAttribute("x", x)
      label.setAttribute("text-anchor", "middle")
      label.setAttribute("font-size", "11")
      label.setAttribute("class", "fill-loam-600")
      label.textContent = s.name
      g.appendChild(shape); g.appendChild(label)
      this.profileLayerTarget.appendChild(g)
      this.profileShapes.push({ shape, label, specimen: s, max })
    })
  }

  // ── 3D légère, LECTURE SEULE (ISC-536, D4) ───────────────────────────────
  //
  // Projection ISOMÉTRIQUE à la main, pas de bibliothèque 3D : la CSP interdit
  // tout script externe, et vendorer 600 ko de moteur 3D pour extruder une
  // grille de 16×9 altitudes serait payer très cher un effet qu'on obtient en
  // trente lignes. Le résultat est du SVG — donc imprimable et inspectable.
  iso(col, row, altitude) {
    const g = this.reliefGeometry
    const x = (col - row) * g.dx + g.originX
    const y = (col + row) * g.dy - (altitude - g.minZ) * g.vscale + g.originY
    return [ x, y ]
  }

  buildRelief() {
    if (!this.hasReliefLayerTarget) return
    const grid = this.payloadValue.relief
    if (!grid || !grid.length) return

    const rows = grid.length, cols = grid[0].length
    const flat = grid.flat().filter((v) => v !== null && v !== undefined)
    const minZ = Math.min(...flat), maxZ = Math.max(...flat)
    this.reliefGeometry = {
      dx: 460 / Math.max(cols, 1), dy: 150 / Math.max(rows, 1),
      vscale: (maxZ - minZ) > 0 ? 90 / (maxZ - minZ) : 0,
      originX: 500 - ((cols - rows) * (460 / Math.max(cols, 1))) / 2,
      originY: 120, minZ: minZ
    }

    const svgns = "http://www.w3.org/2000/svg"
    this.reliefLayerTarget.innerHTML = ""
    // Une facette par maille : teinte du plus bas (sombre) au plus haut (clair).
    for (let r = 0; r < rows - 1; r++) {
      for (let c = 0; c < cols - 1; c++) {
        const coins = [ [ c, r ], [ c + 1, r ], [ c + 1, r + 1 ], [ c, r + 1 ] ]
        const altitudes = coins.map(([ cc, rr ]) => grid[rr][cc])
        if (altitudes.some((a) => a === null || a === undefined)) continue
        const points = coins.map(([ cc, rr ], i) => this.iso(cc, rr, altitudes[i]))
        const moyenne = altitudes.reduce((a, b) => a + b, 0) / 4
        const t = (maxZ - minZ) > 0 ? (moyenne - minZ) / (maxZ - minZ) : 0.5
        const poly = document.createElementNS(svgns, "polygon")
        poly.setAttribute("points", points.map((p) => p.join(",")).join(" "))
        poly.setAttribute("fill", `hsl(95 28% ${(38 + t * 34).toFixed(0)}%)`)
        poly.setAttribute("stroke", "hsl(95 20% 32%)")
        poly.setAttribute("stroke-width", "0.4")
        this.reliefLayerTarget.appendChild(poly)
      }
    }
  }

  // Les volumes de canopée posés SUR le relief, à l'année du curseur.
  renderVolumes(year) {
    if (!this.hasVolumeLayerTarget || !this.reliefGeometry) return
    const grid = this.payloadValue.relief
    if (!grid || !grid.length) return

    const svgns = "http://www.w3.org/2000/svg"
    const rows = grid.length, cols = grid[0].length
    this.volumeLayerTarget.innerHTML = ""
    this.payloadValue.markers.forEach((m) => {
      const col = m.x * (cols - 1), row = m.y * (rows - 1)
      const alt = grid[Math.min(Math.round(row), rows - 1)][Math.min(Math.round(col), cols - 1)]
      if (alt === null || alt === undefined) return
      const f = this.fraction(year, m.maturity_years)
      if (f <= 0) return
      const [ x, y ] = this.iso(col, row, alt)
      const rx = (m.spread_m / 2) * f * 6
      const dome = document.createElementNS(svgns, "ellipse")
      dome.setAttribute("cx", x.toFixed(1)); dome.setAttribute("cy", (y - rx * 0.8).toFixed(1))
      dome.setAttribute("rx", rx.toFixed(1)); dome.setAttribute("ry", (rx * 0.7).toFixed(1))
      dome.setAttribute("fill", `var(--color-strata-${m.strata.replace(/_/g, "-")})`)
      this.volumeLayerTarget.appendChild(dome)
    })
  }

  // ── Rendu d'une image ─────────────────────────────────────────────────────
  render() {
    const p = this.payloadValue
    const i = this.frame
    const year = p.frames[i]

    this.yearLabelTarget.textContent = this.yearLabelTarget.dataset.template
      .replace("{year}", this.formatYear(year)).replace("{horizon}", p.horizon)
    this.globalCoverTarget.textContent = this.globalCoverTarget.dataset.template.replace("{n}", p.global_cover[i])
    this.productionCounterTarget.textContent = this.productionCounterTarget.dataset.template
      .replace("{reached}", p.production_reached[i]).replace("{total}", p.production_total)
    this.fillTitleTarget.textContent = this.fillTitleTarget.dataset.template.replace("{year}", this.formatYear(year))

    this.renderCanopies(year)
    this.renderLabels(i)
    this.renderProfile(year)
    this.renderFill(i)
    this.renderVolumes(year)
    this.renderInsight(i)
    this.renderMilestones(year)
  }

  // LE seul calcul du client : le rayon. Même formule que `GrowthModel`, recalée
  // pour que l'année 0 soit à zéro (la logistique brute vaut déjà 0,09 en 0).
  fraction(year, maturityYears) {
    if (!(year > 0) || !(maturityYears > 0)) return 0
    const k = 5.2, c = 0.42, t = year / maturityYears
    const raw = 1 / (1 + Math.exp(-k * (t - c)))
    const atZero = 1 / (1 + Math.exp(k * c))
    const atOne = 1 / (1 + Math.exp(-k * (1 - c)))
    return Math.min(Math.max((raw - atZero) / (atOne - atZero), 0), 1)
  }

  renderCanopies(year) {
    // px par mètre : la largeur RÉELLE de la scène, pas une constante. Sans
    // calage (width_m absent), on ne dessine aucun disque plutôt qu'un disque faux.
    const width = this.payloadValue.scene_width_m
    if (!width) return
    const scale = 1000 / width
    this.payloadValue.markers.forEach((m, idx) => {
      const circle = this.canopyLayerTarget.children[idx]
      if (!circle) return
      const r = (m.spread_m / 2) * this.fraction(year, m.maturity_years) * scale
      circle.setAttribute("r", r.toFixed(1))
    })
  }

  renderLabels(i) {
    const svg = "http://www.w3.org/2000/svg"
    this.labelLayerTarget.innerHTML = ""
    this.payloadValue.patches.forEach((patch) => {
      const pts = (patch.vertices || []).map((v) => [ v[0] * 1000, v[1] * 620 ])
      if (!pts.length) return
      const cx = pts.reduce((a, p) => a + p[0], 0) / pts.length
      const cy = pts.reduce((a, p) => a + p[1], 0) / pts.length
      const text = document.createElementNS(svg, "text")
      text.setAttribute("x", cx); text.setAttribute("y", cy)
      text.setAttribute("text-anchor", "middle"); text.setAttribute("font-size", "14")
      text.setAttribute("class", "fill-loam-700 font-semibold")
      // En Analyse on veut le CHIFFRE ; en Présentation, l'état en mots.
      const right = this.modeValue === "analysis"
        ? `${patch.cover[i]}% ${this.element.dataset.coverWord}`
        : this.element.dataset[`state${this.capitalize(patch.state[i])}`]
      text.textContent = `${patch.name} · ${right}`
      this.labelLayerTarget.appendChild(text)
    })
  }

  renderProfile(year) {
    (this.profileShapes || []).forEach(({ shape, label, specimen, max }) => {
      const h = specimen.height_m * this.fraction(year, specimen.maturity_years)
      const py = 420 - (h / max) * 400
      const rx = Math.max((specimen.spread_m / 2) * this.fraction(year, specimen.maturity_years) * 10, 4)
      shape.setAttribute("cy", py.toFixed(1))
      shape.setAttribute("rx", rx.toFixed(1))
      shape.setAttribute("ry", Math.max((420 - py) / 2, 4).toFixed(1))
      label.setAttribute("y", (py - 6).toFixed(1))
    })
  }

  renderFill(i) {
    this.fillBarTargets.forEach((bar) => {
      const serie = this.payloadValue.strata_fill[bar.dataset.strata] || []
      bar.style.width = `${serie[i] || 0}%`
    })
    this.fillValueTargets.forEach((el) => {
      const serie = this.payloadValue.strata_fill[el.dataset.strata] || []
      el.textContent = `${serie[i] || 0}%`
    })
  }

  renderInsight(i) {
    const shading = this.payloadValue.shading[i]
    const d = this.insightTarget.dataset
    this.insightTarget.textContent = ""
    if (this.modeValue === "analysis") {
      const advice = shading < 30 ? d.adviceLight : (shading < 65 ? d.adviceClosing : d.adviceShaded)
      // Deux phrases distinctes : la MESURE, puis ce qu'on en fait. Collées sur
      // une ligne, elles se lisaient comme une seule phrase bancale.
      this.insightTarget.appendChild(this.line(d.shadingTemplate.replace("{n}", shading), "font-semibold"))
      this.insightTarget.appendChild(this.line(advice))
    } else {
      const cover = this.payloadValue.global_cover[i]
      const narration = cover < 30 ? d.narrationYoung : (cover < 85 ? d.narrationGrowing : d.narrationMature)
      this.insightTarget.appendChild(this.line(narration))
    }
  }

  renderMilestones(year) {
    this.milestoneTargets.forEach((chip) => {
      const reached = Number(chip.dataset.year) <= year
      chip.classList.toggle("border-brand-500", reached)
      chip.classList.toggle("bg-brand-50", reached)
      const check = chip.querySelector("[data-temporal-scene-target=milestoneCheck]")
      if (check) check.textContent = reached ? "✓" : "○"
    })
  }

  line(text, className = "") {
    const span = document.createElement("span")
    span.textContent = text
    if (className) span.className = className
    return span
  }

  formatYear(year) { return Number.isInteger(year) ? year : year.toFixed(2).replace(/0$/, "").replace(".", ",") }
  capitalize(s) { return s.replace(/_([a-z])/g, (_, c) => c.toUpperCase()).replace(/^./, (c) => c.toUpperCase()) }
}
