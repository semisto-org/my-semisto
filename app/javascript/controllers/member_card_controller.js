import { Controller } from "@hotwired/stimulus"

// 2026-11-04 — LA CARTE DE MEMBRE animée (refonte « forêt comestible »).
//
//   • elle suit la main (souris) ou le téléphone qu'on penche : reflet et
//     relief bougent (variables CSS --rx, --ry, --gx, --gy) ;
//   • elle se retourne d'un geste (clic, toucher, ou le bouton « Retourner ») ;
//   • les réglages « À ton image » s'appliquent en direct, avant d'enregistrer ;
//   • « Ajouter à mon téléphone » la redessine en image (canvas) et l'offre au
//     partage du téléphone, sinon la télécharge.
//
// Rien ne bouge quand la personne a demandé moins d'animations.
export default class extends Controller {
  static targets = ["tilt", "flip", "turn", "face", "plant", "name", "phrase", "stamps", "semos"]
  static values = { file: String, shareTitle: String }

  connect() {
    this.calm = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.onOrientation = this.orientation.bind(this)
    if (!this.calm && window.DeviceOrientationEvent && window.matchMedia("(pointer: coarse)").matches) {
      if (typeof DeviceOrientationEvent.requestPermission !== "function") {
        window.addEventListener("deviceorientation", this.onOrientation)
      }
    }
  }

  disconnect() {
    window.removeEventListener("deviceorientation", this.onOrientation)
  }

  // ── Le relief ──────────────────────────────────────────────────────────
  tilt(event) {
    if (this.calm || event.pointerType === "touch") return
    const box = this.tiltTarget.getBoundingClientRect()
    this.lean((event.clientX - box.left) / box.width, (event.clientY - box.top) / box.height)
  }

  orientation(event) {
    if (event.gamma == null || event.beta == null) return
    const x = Math.min(Math.max((event.gamma + 30) / 60, 0), 1)
    const y = Math.min(Math.max((event.beta - 20) / 50, 0), 1)
    this.lean(x, y)
  }

  lean(x, y) {
    const style = this.flipTarget.style
    style.setProperty("--ry", `${((x - 0.5) * 24).toFixed(2)}deg`)
    style.setProperty("--rx", `${((0.5 - y) * 18).toFixed(2)}deg`)
    style.setProperty("--gx", (x * 100).toFixed(1))
    style.setProperty("--gy", (y * 100).toFixed(1))
    this.tiltTarget.classList.add("is-moving")
  }

  rest() {
    this.tiltTarget.classList.remove("is-moving")
    ;["--rx", "--ry", "--gx", "--gy"].forEach((name) => this.flipTarget.style.removeProperty(name))
  }

  // ── Recto, verso ───────────────────────────────────────────────────────
  flip() {
    this.askOrientation()
    this.turned = !this.flipTarget.classList.contains("is-turned")
    this.show(this.turned)
  }

  show(back) {
    this.flipTarget.classList.toggle("is-turned", back)
    if (this.hasTurnTarget) this.turnTarget.setAttribute("aria-pressed", String(back))
  }

  // iOS ne donne l'inclinaison qu'après un geste de la personne.
  askOrientation() {
    if (this.asked || this.calm || typeof window.DeviceOrientationEvent?.requestPermission !== "function") return
    this.asked = true
    DeviceOrientationEvent.requestPermission()
      .then((state) => { if (state === "granted") window.addEventListener("deviceorientation", this.onOrientation) })
      .catch(() => {})
  }

  // ── À ton image, en direct ─────────────────────────────────────────────
  plant(event) {
    const input = event.target
    this.plantTarget.src = input.dataset.src
    this.plantTarget.className = `mc__plant mc__plant--${input.dataset.plant}`
    this.show(false)
  }

  fruit(event) {
    const face = this.faceTarget
    ;[...face.classList].filter((name) => name.startsWith("mc-fruit--")).forEach((name) => face.classList.remove(name))
    face.classList.add(`mc-fruit--${event.target.value}`)
    this.show(false)
  }

  phrase(event) {
    const text = event.target.value.trim()
    this.phraseTarget.hidden = text === ""
    this.phraseTarget.textContent = text === "" ? "" : `« ${text} »`
    this.show(false)
  }

  toggle(event) {
    const name = event.target.dataset.target
    this[`${name}Targets`].forEach((element) => { element.hidden = !event.target.checked })
    this.show(true)
  }

  // ── Ajouter à mon téléphone ────────────────────────────────────────────
  async download() {
    let blob
    try {
      blob = await this.render(true)
    } catch (_tainted) {
      blob = await this.render(false) // une photo d'un autre domaine : les initiales prennent sa place
    }
    if (!blob) return
    const file = new File([blob], this.fileValue, { type: "image/png" })
    if (navigator.canShare && navigator.canShare({ files: [file] })) {
      try {
        await navigator.share({ files: [file], title: this.shareTitleValue })
        return
      } catch (error) {
        if (error.name === "AbortError") return
      }
    }
    const link = document.createElement("a")
    link.href = URL.createObjectURL(blob)
    link.download = this.fileValue
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(link.href), 4000)
  }

  // Redessine le recto à plat, aux proportions mesurées sur la page.
  async render(withPhoto) {
    await document.fonts?.ready
    const face = this.faceTarget
    const flip = this.flipTarget
    const saved = { transform: flip.style.transform, transition: flip.style.transition }
    flip.style.transition = "none"
    flip.style.transform = "none"
    void flip.offsetWidth
    const frame = face.getBoundingClientRect()
    const W = 1080
    const H = Math.round(W / (frame.width / frame.height))
    const k = W / frame.width
    const at = (element) => {
      const r = element.getBoundingClientRect()
      return { x: (r.left - frame.left) * k, y: (r.top - frame.top) * k, w: r.width * k, h: r.height * k }
    }
    const parts = {
      plant: at(this.plantTarget),
      logo: at(face.querySelector(".mc__logo")),
      chip: at(face.querySelector(".mc__chip")),
      avatar: at(face.querySelector(".mc__face")),
      name: at(this.nameTarget),
      phrase: this.phraseTarget.hidden ? null : at(this.phraseTarget),
      meta: [...face.querySelectorAll(".mc__meta > span")].map((span) => ({ box: at(span), text: span.textContent.trim() }))
    }
    flip.style.transform = saved.transform
    void flip.offsetWidth
    requestAnimationFrame(() => { flip.style.transition = saved.transition })

    const canvas = document.createElement("canvas")
    canvas.width = W
    canvas.height = H
    const ctx = canvas.getContext("2d")
    const css = getComputedStyle(face)
    const tone = (name) => css.getPropertyValue(name).trim()

    ctx.save()
    this.rounded(ctx, 0, 0, W, H, 22 * k)
    ctx.clip()
    const ground = ctx.createRadialGradient(W, 0, 0, W, 0, Math.hypot(W, H) * 1.2)
    ground.addColorStop(0, tone("--mc-a"))
    ground.addColorStop(0.42, tone("--mc-b"))
    ground.addColorStop(1, tone("--mc-c"))
    ctx.fillStyle = ground
    ctx.fillRect(0, 0, W, H)
    if (ctx.createConicGradient) {
      const holo = ctx.createConicGradient((210 * Math.PI) / 180, W * 0.7, H * 0.6)
      ;["rgba(201,216,74,.2)", "rgba(242,169,0,.16)", "rgba(200,48,94,.16)", "rgba(35,71,102,.16)", "rgba(201,216,74,.2)"]
        .forEach((color, i, all) => holo.addColorStop(i / (all.length - 1), color))
      ctx.globalCompositeOperation = "screen"
      ctx.fillStyle = holo
      ctx.fillRect(0, 0, W, H)
      ctx.globalCompositeOperation = "source-over"
    }
    const glare = ctx.createLinearGradient(0, 0, W, H * 0.5)
    glare.addColorStop(0.38, "rgba(255,255,255,0)")
    glare.addColorStop(0.46, "rgba(255,255,255,.22)")
    glare.addColorStop(0.52, "rgba(255,255,255,.04)")
    glare.addColorStop(0.6, "rgba(255,255,255,0)")
    ctx.fillStyle = glare
    ctx.fillRect(0, 0, W, H)

    const plant = this.plantTarget
    if (plant.complete && plant.naturalWidth) {
      const ratio = Math.min(parts.plant.w / plant.naturalWidth, parts.plant.h / plant.naturalHeight)
      const w = plant.naturalWidth * ratio
      const h = plant.naturalHeight * ratio
      ctx.shadowColor = "rgba(0,0,0,.25)"
      ctx.shadowBlur = 14 * k
      ctx.shadowOffsetY = 6 * k
      ctx.drawImage(plant, parts.plant.x + parts.plant.w - w, parts.plant.y + parts.plant.h - h, w, h)
      ctx.shadowColor = "transparent"
    }

    ctx.fillStyle = "#fff"
    ctx.textBaseline = "top"
    const logo = face.querySelector(".mc__logo")
    this.write(ctx, logo.firstChild.textContent.trim(), logo, parts.logo.x, parts.logo.y, k)
    const small = logo.querySelector("small")
    const smallBox = small.getBoundingClientRect()
    const logoBox = logo.getBoundingClientRect()
    ctx.globalAlpha = 0.78
    this.write(ctx, small.textContent.trim().toUpperCase(), small, parts.logo.x, parts.logo.y + (smallBox.top - logoBox.top) * k, k)
    ctx.globalAlpha = 1

    const chip = ctx.createLinearGradient(parts.chip.x, parts.chip.y, parts.chip.x + parts.chip.w, parts.chip.y + parts.chip.h)
    chip.addColorStop(0, "#f5e27a")
    chip.addColorStop(1, "#c9a43a")
    ctx.fillStyle = chip
    this.rounded(ctx, parts.chip.x, parts.chip.y, parts.chip.w, parts.chip.h, 7 * k)
    ctx.fill()

    await this.avatar(ctx, face.querySelector(".mc__face"), parts.avatar, withPhoto)

    ctx.fillStyle = "#fff"
    ctx.shadowColor = "rgba(0,0,0,.28)"
    ctx.shadowBlur = 10 * k
    ctx.shadowOffsetY = 1 * k
    this.write(ctx, this.nameTarget.textContent.trim(), this.nameTarget, parts.name.x, parts.name.y, k)
    if (parts.phrase) {
      ctx.globalAlpha = 0.92
      this.wrap(ctx, this.phraseTarget.textContent.trim(), this.phraseTarget, parts.phrase, k)
      ctx.globalAlpha = 1
    }
    ctx.globalAlpha = 0.88
    parts.meta.forEach(({ box, text }, i) => {
      let x = box.x
      if (i === 0) {
        ctx.fillStyle = "#c9d84a"
        ctx.beginPath()
        ctx.arc(x + 4 * k, box.y + box.h / 2, 4 * k, 0, Math.PI * 2)
        ctx.fill()
        x += 14 * k
      }
      ctx.fillStyle = "#fff"
      this.write(ctx, text.toUpperCase(), face.querySelector(".mc__meta > span"), x, box.y + 1 * k, k)
    })
    ctx.shadowColor = "transparent"
    ctx.restore()

    return new Promise((resolve) => canvas.toBlob(resolve, "image/png"))
  }

  write(ctx, text, element, x, y, k) {
    const style = getComputedStyle(element)
    ctx.font = `${style.fontWeight} ${parseFloat(style.fontSize) * k}px ${style.fontFamily}`
    if ("letterSpacing" in ctx) ctx.letterSpacing = style.letterSpacing === "normal" ? "0px" : `${parseFloat(style.letterSpacing) * k}px`
    ctx.fillText(text, x, y)
  }

  wrap(ctx, text, element, box, k) {
    const style = getComputedStyle(element)
    ctx.font = `${style.fontWeight} ${parseFloat(style.fontSize) * k}px ${style.fontFamily}`
    if ("letterSpacing" in ctx) ctx.letterSpacing = "0px"
    const lineHeight = parseFloat(style.lineHeight) * k || parseFloat(style.fontSize) * k * 1.2
    const lines = []
    let line = ""
    text.split(" ").forEach((word) => {
      const next = line ? `${line} ${word}` : word
      if (ctx.measureText(next).width > box.w + 2 && line) {
        lines.push(line)
        line = word
      } else {
        line = next
      }
    })
    if (line) lines.push(line)
    // Autant de lignes que la carte en montre (deux), la dernière coupée « … ».
    const room = Math.max(1, Math.round(box.h / lineHeight))
    const shown = lines.slice(0, room)
    if (lines.length > room) shown[room - 1] = `${shown[room - 1].replace(/\s*\S*$/, "")}…`
    shown.forEach((text, i) => ctx.fillText(text, box.x, box.y + i * lineHeight))
  }

  async avatar(ctx, element, box, withPhoto) {
    const r = box.w / 2
    const cx = box.x + r
    const cy = box.y + r
    ctx.save()
    ctx.beginPath()
    ctx.arc(cx, cy, r, 0, Math.PI * 2)
    ctx.fillStyle = getComputedStyle(element).backgroundColor
    ctx.fill()
    ctx.clip()
    const photo = element.querySelector("img")
    let drawn = false
    if (withPhoto && photo) {
      try {
        const image = await this.load(photo.currentSrc || photo.src)
        const side = Math.min(image.naturalWidth, image.naturalHeight)
        ctx.drawImage(image, (image.naturalWidth - side) / 2, (image.naturalHeight - side) / 2, side, side, box.x, box.y, box.w, box.h)
        drawn = true
      } catch (_missing) { /* les initiales */ }
    }
    if (!drawn) {
      const style = getComputedStyle(element)
      ctx.fillStyle = "#fff"
      ctx.textAlign = "center"
      ctx.textBaseline = "middle"
      ctx.font = `700 ${parseFloat(style.fontSize) * (box.w / element.getBoundingClientRect().width)}px ${style.fontFamily}`
      ctx.fillText(element.textContent.trim(), cx, cy)
      ctx.textAlign = "start"
      ctx.textBaseline = "top"
    }
    ctx.restore()
    ctx.save()
    ctx.beginPath()
    ctx.arc(cx, cy, r - 1.5, 0, Math.PI * 2)
    ctx.strokeStyle = "rgba(255,255,255,.9)"
    ctx.lineWidth = 3 * (box.w / 64)
    ctx.stroke()
    ctx.restore()
  }

  load(src) {
    return new Promise((resolve, reject) => {
      const image = new Image()
      image.crossOrigin = "anonymous"
      image.onload = () => resolve(image)
      image.onerror = reject
      image.src = src
    })
  }

  rounded(ctx, x, y, w, h, r) {
    ctx.beginPath()
    ctx.moveTo(x + r, y)
    ctx.arcTo(x + w, y, x + w, y + h, r)
    ctx.arcTo(x + w, y + h, x, y + h, r)
    ctx.arcTo(x, y + h, x, y, r)
    ctx.arcTo(x, y, x + w, y, r)
    ctx.closePath()
  }
}
