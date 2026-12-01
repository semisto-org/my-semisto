import { Controller } from "@hotwired/stimulus"

// #110 (Basecamp art. 1056) — record a voice note in a composer with the browser
// MediaRecorder API and attach the resulting audio blob to the form's hidden file
// input (name="…​[voice_note]"). Shows an elapsed-time indicator while recording and
// a playback preview once stopped, with a discard action. The backend concern
// HasVoiceNote (already shipped) validates the blob's audio content-type.
//
// #870 — LE GESTE D'ABANDON EXISTE MAINTENANT PENDANT L'ENREGISTREMENT.
// Michael, 2026-08-24 : « je n'avais pas vu le lien "Retirer" et j'avais cliqué
// sur la croix, qui ferme la sidebar. » Il ne l'avait pas vu parce qu'il
// n'existait pas : `discard` restait `hidden` jusqu'à `finalize()`, donc jusqu'à
// l'ARRÊT. Pendant qu'on enregistrait, la seule croix de l'écran était celle qui
// ferme tout. Le geste le plus destructeur était le seul visible.
export default class extends Controller {
  static targets = ["input", "button", "label", "status", "preview", "discard", "cancel"]

  connect() {
    this.recording = false
    this.mediaRecorder = null
    this.chunks = []
    this.timer = null
    this.seconds = 0
    this.annule = false
  }

  disconnect() {
    clearInterval(this.timer)
    this.signalerEnregistrement(false)
    this.releaseStream()
  }

  toggle() {
    this.recording ? this.stop() : this.start()
  }

  async start() {
    if (!navigator.mediaDevices || typeof window.MediaRecorder === "undefined") {
      this.showStatus(this.buttonTarget.dataset.unsupported || "")
      return
    }
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch (_e) {
      this.showStatus(this.buttonTarget.dataset.denied || "")
      return
    }
    this.chunks = []
    this.annule = false
    this.mediaRecorder = new MediaRecorder(this.stream)
    this.mediaRecorder.addEventListener("dataavailable", (e) => { if (e.data && e.data.size) this.chunks.push(e.data) })
    this.mediaRecorder.addEventListener("stop", () => this.finalize())
    this.mediaRecorder.start()

    this.recording = true
    this.seconds = 0
    this.labelTarget.textContent = this.buttonTarget.dataset.stopLabel
    this.buttonTarget.classList.add("text-red-600")
    this.showStatus("● 0:00")
    this.timer = setInterval(() => this.tick(), 1000)

    // Le geste d'abandon naît AVEC l'enregistrement — c'est tout le sujet de #870.
    if (this.hasCancelTarget) this.cancelTarget.hidden = false
    this.signalerEnregistrement(true)
  }

  stop() {
    if (this.mediaRecorder && this.mediaRecorder.state !== "inactive") this.mediaRecorder.stop()
    this.recording = false
    clearInterval(this.timer)
    this.labelTarget.textContent = this.buttonTarget.dataset.recordLabel
    this.buttonTarget.classList.remove("text-red-600")
    if (this.hasCancelTarget) this.cancelTarget.hidden = true
    this.signalerEnregistrement(false)
    this.releaseStream()
  }

  // #870 — annuler PENDANT l'enregistrement : on arrête, et on ne garde rien.
  //
  // `stop()` déclenche `finalize()` par l'écouteur `stop` du MediaRecorder. Sans
  // ce drapeau, l'enregistrement qu'on vient d'annuler serait quand même attaché
  // au formulaire — l'utilisateur enverrait ce qu'il croyait avoir jeté.
  cancel() {
    this.annule = true
    this.stop()
    this.discard()
  }

  finalize() {
    if (this.annule) {
      this.annule = false
      this.chunks = []
      return
    }

    const type = (this.mediaRecorder && this.mediaRecorder.mimeType) || "audio/webm"
    const blob = new Blob(this.chunks, { type })
    const ext = type.includes("ogg") ? "ogg" : type.includes("mp4") ? "m4a" : "webm"
    const file = new File([blob], `voice-note.${ext}`, { type })

    const dt = new DataTransfer()
    dt.items.add(file)
    this.inputTarget.files = dt.files

    this.previewTarget.src = URL.createObjectURL(blob)
    this.previewTarget.hidden = false
    this.discardTarget.hidden = false
    this.showStatus("")
    this.annoncerChangement()
  }

  discard() {
    if (this.hasCancelTarget) this.cancelTarget.hidden = true
    this.signalerEnregistrement(false)
    this.inputTarget.value = ""
    this.previewTarget.hidden = true
    this.previewTarget.removeAttribute("src")
    this.discardTarget.hidden = true
    this.showStatus("")
    this.annoncerChangement()
  }

  // Poser `files` par le code ne déclenche AUCUN `change` : le composer de chat
  // ne savait donc jamais qu'une note vocale attendait, et gardait « Envoyer »
  // inerte (Michael, 2026-10-05 : « ça enregistre, puis rien ne part »). On
  // émet l'événement que le navigateur aurait émis pour un fichier choisi.
  annoncerChangement() {
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  tick() {
    this.seconds += 1
    const m = Math.floor(this.seconds / 60)
    const s = String(this.seconds % 60).padStart(2, "0")
    this.showStatus(`● ${m}:${s}`)
  }

  showStatus(text) {
    if (!text) {
      this.statusTarget.hidden = true
      this.statusTarget.textContent = ""
      return
    }
    this.statusTarget.hidden = false
    this.statusTarget.textContent = text
  }

  // #870 — un enregistrement en cours ne doit pas disparaître SANS UN MOT quand
  // on ferme la sidebar. Le drapeau vit sur `<body>` : le contrôleur de la
  // sidebar le lit sans avoir à connaître celui-ci, et sans couplage entre les
  // deux. Le composer plein écran le pose aussi — il ne coûte rien là où
  // personne ne le lit.
  signalerEnregistrement(actif) {
    if (actif) {
      document.body.dataset.voiceRecording = "true"
    } else {
      delete document.body.dataset.voiceRecording
    }
  }

  releaseStream() {
    if (this.stream) {
      this.stream.getTracks().forEach((t) => t.stop())
      this.stream = null
    }
  }
}
