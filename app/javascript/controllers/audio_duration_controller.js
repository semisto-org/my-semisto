import { Controller } from "@hotwired/stimulus"

// Shows the real length of a voice note BEFORE it is played.
//
// Two causes made every note read "0:00 / 0:00" until play was pressed:
//
// 1. `preload="none"`: the browser fetched nothing, so it knew no duration.
//    The player now asks for `preload="metadata"` (a few kilobytes).
//
// 2. Notes recorded in the browser (MediaRecorder, WebM/Opus in Chrome and
//    Firefox) carry NO duration in their header: once metadata is loaded,
//    `duration` is `Infinity`. The known workaround is to seek far past the
//    end: the browser then reads the file to its last frame, learns the real
//    length and fires `durationchange`. We put the cursor back at 0 and the
//    native player shows the right total, without playing a single sound.
//
// Without JavaScript the native player still works: only the duration waits
// for play, as before.
export default class extends Controller {
  connect() {
    this.onMetadata = this.onMetadata.bind(this)
    this.element.addEventListener("loadedmetadata", this.onMetadata)
    if (this.element.readyState >= 1) this.onMetadata()
  }

  disconnect() {
    this.element.removeEventListener("loadedmetadata", this.onMetadata)
    if (this.onDurationChange) this.element.removeEventListener("durationchange", this.onDurationChange)
  }

  onMetadata() {
    const audio = this.element
    if (Number.isFinite(audio.duration) || this.probing) return

    this.probing = true
    this.onDurationChange = () => {
      if (!Number.isFinite(audio.duration)) return
      audio.removeEventListener("durationchange", this.onDurationChange)
      this.onDurationChange = null
      audio.currentTime = 0
      this.probing = false
    }
    audio.addEventListener("durationchange", this.onDurationChange)
    audio.currentTime = Number.MAX_SAFE_INTEGER
  }
}
