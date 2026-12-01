import { Controller } from "@hotwired/stimulus"

// Composer d'événement (Calendrier) : révèle la configuration de récurrence
// personnalisée selon le choix « Répéter », et le champ « Jusqu'au » dès qu'une
// récurrence est active. Progressive enhancement — sans JS, tous les champs sont
// simplement visibles (le backend ignore ceux qui ne s'appliquent pas).
//
// 2026-10-28 (Michael) :
//   · « Toute la journée » masque ET désactive les heures — un champ désactivé
//     n'est pas posté, et l'heure absente vaut 00:00 côté serveur ;
//   · un organisateur choisi rejoint aussitôt « Qui participe ? », d'où l'on
//     peut le retirer avant d'enregistrer.
//
// 2026-11-27 (Michael) — « la plupart des événements sont sur la même journée » :
//   · à la création, la fin se pose d'elle-même le jour du début, une heure après ;
//   · déplacer le début (date ou heure) déplace la fin en gardant la durée ;
//   · une heure de fin saisie sans date prend le jour du début ;
//   · modifier la fin redéfinit la durée que le début fera ensuite voyager ;
//   · comme Google Agenda, la date de fin se cache tant que l'événement tient sur
//     une journée ; « Sur plusieurs jours » la révèle (et elle reste visible).
const DEFAULT_DURATION_MS = 60 * 60 * 1000

export default class extends Controller {
  static targets = ["recurrence", "customWeekly", "customMonthly", "until", "allDay", "participants", "multiDay"]
  static values = { new: Boolean }

  connect() {
    this.sync()
    this.syncAllDay()
    this.duration = this.currentDuration()
    if (this.newValue) this.fillEndFromStart()
    this.multiDayShown = false
    this.syncEndDate()
  }

  revealEndDate() {
    this.multiDayShown = true
    this.syncEndDate()
    this.field("ends_at_date")?.focus()
  }

  // Date de fin cachée quand elle égale celle du début (ou qu'il n'y a pas de
  // début) ; en « Toute la journée », c'est tout le champ Fin qui se replie.
  syncEndDate() {
    const endDate = this.field("ends_at_date")
    if (!endDate) return

    const startDate = this.field("starts_at_date")?.value
    const sameDay = !endDate.value || endDate.value === startDate
    const collapse = sameDay && !this.multiDayShown
    const allDay = this.hasAllDayTarget && this.allDayTarget.checked
    // `invisible` et non `hidden` : la case garde sa place, l'heure de fin reste
    // alignée sur celle du début.
    endDate.classList.toggle("invisible", collapse)
    endDate.tabIndex = collapse ? -1 : 0
    const field = endDate.closest(".field")
    if (field) field.hidden = collapse && allDay
    if (this.hasMultiDayTarget) this.multiDayTarget.hidden = !collapse
  }

  // Un `change` sur l'un des quatre champs de date/heure (délégué depuis la grille).
  syncEnd(event) {
    const name = event.target.name || ""
    if (name.startsWith("schedule_entry[starts_at_")) {
      this.fillEndFromStart()
    } else if (name.startsWith("schedule_entry[ends_at_")) {
      const end = this.field("ends_at_date")
      const start = this.field("starts_at_date")
      if (end && start && !end.value && start.value) end.value = start.value
      const duration = this.currentDuration()
      if (duration !== null && duration >= 0) this.duration = duration
    }
    this.syncEndDate()
  }

  fillEndFromStart() {
    const start = this.read("starts_at")
    if (!start) return

    const end = new Date(start.getTime() + (this.duration ?? DEFAULT_DURATION_MS))
    this.write("ends_at", end)
    if (this.duration === null || this.duration === undefined) this.duration = DEFAULT_DURATION_MS
  }

  currentDuration() {
    const start = this.read("starts_at")
    const end = this.read("ends_at")
    if (!start || !end) return null
    return end.getTime() - start.getTime()
  }

  field(suffix) {
    return this.element.querySelector(`[name="schedule_entry[${suffix}]"]`)
  }

  // Date locale lue des deux champs natifs ; heure absente = minuit, comme le serveur.
  read(attr) {
    const date = this.field(`${attr}_date`)?.value
    if (!date) return null
    const time = this.field(`${attr}_time`)?.value || "00:00"
    const [y, m, d] = date.split("-").map(Number)
    const [hh, mm] = time.split(":").map(Number)
    const value = new Date(y, m - 1, d, hh, mm)
    return Number.isNaN(value.getTime()) ? null : value
  }

  write(attr, value) {
    const pad = (n) => String(n).padStart(2, "0")
    const date = this.field(`${attr}_date`)
    const time = this.field(`${attr}_time`)
    if (date) date.value = `${value.getFullYear()}-${pad(value.getMonth() + 1)}-${pad(value.getDate())}`
    if (time) time.value = `${pad(value.getHours())}:${pad(value.getMinutes())}`
  }

  syncAllDay() {
    const allDay = this.hasAllDayTarget && this.allDayTarget.checked
    this.element.querySelectorAll('input[type="time"]').forEach((input) => {
      input.hidden = allDay
      input.disabled = allDay
    })
    if (this.multiDayShown !== undefined) this.syncEndDate()
  }

  // `people-picker:chosen` remonte du champ des organisateurs : on pose la même
  // personne dans le champ des participants, s'il n'y est pas déjà.
  organizerChosen(event) {
    if (!this.hasParticipantsTarget) return

    const picker = this.participantsTarget.querySelector("[data-controller~='people-picker']")
    const controller = picker && this.application.getControllerForElementAndIdentifier(picker, "people-picker")
    controller?.addById(event.detail.id)
  }

  sync() {
    const value = this.hasRecurrenceTarget ? this.recurrenceTarget.value : "none"
    this.toggle(this.customWeeklyTargets, value === "weekly_custom")
    this.toggle(this.customMonthlyTargets, value === "monthly_custom")
    this.toggle(this.untilTargets, value !== "none")
  }

  toggle(elements, show) {
    elements.forEach((el) => { el.hidden = !show })
  }
}
