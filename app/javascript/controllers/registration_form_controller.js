import { Controller } from "@hotwired/stimulus"

// Formulaire public d'inscription à une activité Academy.
//  - valide le numéro de téléphone (formats belges 04xx… / +32…, ou international +…)
//  - montre les champs « localité de départ » quand un covoiturage est cherché/proposé
//  - recalcule le total (tarif + formules, intégral ou acompte) et met à jour le bouton
//    « Payer X € via Bancontact → » selon le mode de paiement choisi
//  - applique un code promo (2026-10-07) : « Appliquer » le fait contrôler par le
//    serveur, puis les montants affichés tiennent compte de la réduction. La
//    soumission recontrôle tout — ce calcul-ci n'est qu'un aperçu.
export default class extends Controller {
  static targets = ["phone", "phoneError", "departure", "city", "submit", "submitLabel",
    "methodSection", "methodRadio", "stripeNote", "fullAmount", "depositAmount", "companions",
    "promoInput", "promoMessage", "installmentsOption", "installmentsFrom", "installmentsPanel",
    "installmentsCount", "installmentsLimit", "installmentsCalendar", "installmentsTotal", "installmentsCommitment",
    "installmentsCommitmentText", "methodOption", "methodGrid"]
  static values = { stripe: Boolean, payVia: String, submitLabel: String, phoneInvalid: String,
    promoUrl: String, promoTotal: String, promoError: String,
    today: String, installmentsMax: Number, installmentsMinCents: Number, installmentsSubmit: String,
    installmentsCommitment: String, installmentsFrom: String, installmentsLimit: String, installmentLabel: String, todayLabel: String }

  connect() {
    this.promo = null
    this.refresh()
    this.toggleDeparture()
    // Formulaire ré-affiché après une erreur : le code saisi est ré-appliqué.
    if (this.hasPromoInputTarget && this.promoInputTarget.value.trim() !== "") this.applyPromo()
  }

  // ── Code promo ─────────────────────────────────────────────────────────────
  async applyPromo() {
    if (!this.hasPromoInputTarget) return
    const code = this.promoInputTarget.value.trim()
    if (code === "") return this.clearPromo()

    try {
      const response = await fetch(`${this.promoUrlValue}?code=${encodeURIComponent(code)}`,
        { headers: { Accept: "application/json" } })
      const data = await response.json()
      this.promo = data.valid ? data : null
      this.promoText = data.message || this.promoErrorValue
    } catch (_error) {
      this.promo = null
      this.promoText = this.promoErrorValue
    }
    this.refresh()
  }

  clearPromo() {
    if (this.promo === null && !this.promoText) return
    this.promo = null
    this.promoText = null
    this.refresh()
  }

  // La même règle que `PromoCode#discount_for` : jamais plus que le prix.
  discountFor(price) {
    if (!this.promo || price <= 0) return 0
    const amount = this.promo.amount_cents || 0
    let off = 0
    if (this.promo.kind === "percent") off = Math.round(price * (this.promo.percent_off || 0) / 100)
    else if (this.promo.kind === "amount") off = amount
    else if (this.promo.kind === "price") off = price - amount
    return Math.min(Math.max(off, 0), price)
  }

  renderPromo() {
    if (!this.hasPromoMessageTarget) return
    const el = this.promoMessageTarget
    el.hidden = !this.promoText
    if (!this.promoText) return

    let text = this.promoText
    const chosen = this.element.querySelector("input[name='participant[pricing]']:checked")
    const price = chosen ? parseInt(chosen.dataset.priceCents || "0", 10) : 0
    if (this.promo && price > 0) {
      text += " " + this.promoTotalValue
        .replace("%{amount}", this.formatEur(price - this.discountFor(price)))
        .replace("%{before}", this.formatEur(price))
    }
    el.textContent = text
    el.classList.toggle("text-feuille-700", !!this.promo)
    el.classList.toggle("text-danger-700", !this.promo)
  }

  // ── Téléphone ──────────────────────────────────────────────────────────────
  validatePhone() {
    if (!this.hasPhoneTarget) return
    const raw = this.phoneTarget.value.trim()
    const compact = raw.replace(/[\s.\-\/()]/g, "")
    // Belgique : 0470123456 / 081123456 ou +32470123456 ; sinon international +…
    const valid = raw === "" ||
      /^0[1-9]\d{7,8}$/.test(compact) ||
      /^\+32[1-9]\d{7,8}$/.test(compact) ||
      /^00?32[1-9]\d{7,8}$/.test(compact) ||
      /^\+[1-9]\d{6,14}$/.test(compact)
    this.phoneTarget.setCustomValidity(valid ? "" : this.phoneInvalidValue)
    if (this.hasPhoneErrorTarget) this.phoneErrorTarget.hidden = valid
    return valid
  }

  // ── Covoiturage ────────────────────────────────────────────────────────────
  toggleDeparture() {
    const chosen = this.element.querySelector("input[name='participant[carpooling]']:checked")?.value
    const active = chosen === "seeking" || chosen === "offering"
    if (this.hasDepartureTarget) this.departureTarget.hidden = !active
    if (this.hasCityTarget) this.cityTarget.required = active
  }

  // ── Total + bouton de paiement ─────────────────────────────────────────────
  refresh() {
    this.toggleCompanions()
    this.renderPromo()
    this.renderInstallments()
    const installments = this.installmentsChosen()
    const plan = installments ? this.installmentRows(this.totalCentsFor(false), this.installmentCount()) : null
    const cents = plan ? plan[0].cents : this.totalCents()
    const payable = this.stripeValue && cents > 0
    if (this.hasMethodSectionTarget) this.methodSectionTarget.hidden = !payable
    if (this.hasStripeNoteTarget) this.stripeNoteTarget.hidden = !payable

    // Montants affichés sur les options « Paiement intégral » / « Acompte ».
    if (this.hasFullAmountTarget) {
      const full = this.totalCentsFor(false)
      this.fullAmountTarget.textContent = full > 0 ? this.formatEur(full) : ""
    }
    if (this.hasDepositAmountTarget) {
      const dep = this.totalCentsFor(true)
      this.depositAmountTarget.textContent = dep > 0 ? this.formatEur(dep) : ""
    }

    if (!this.hasSubmitLabelTarget) return
    if (payable) {
      const method = this.methodRadioTargets.find((r) => r.checked)
      const label = method?.dataset.methodLabel || ""
      const template = plan ? this.installmentsSubmitValue : this.payViaValue
      this.submitLabelTarget.textContent = template
        .replace("%{amount}", this.formatEur(cents))
        .replace("%{method}", label) + " →"
    } else {
      this.submitLabelTarget.textContent = this.submitLabelValue
    }
  }

  // ── Payer en plusieurs fois (2026-12-16) ───────────────────────────────────
  // Le même calcul que `PaymentPlan.self_service_rows` : des mensualités égales
  // en euros ronds, l'arrondi sur la première, le même jour des mois suivants.
  // Le serveur refait tout à la soumission : ce calendrier n'est qu'un aperçu.
  installmentsChosen() {
    return this.element.querySelector("input[name='participant[payment_type]']:checked")?.value === "installments"
  }

  maxInstallments(total) {
    return Math.min(this.installmentsMaxValue || 6, Math.floor(total / (this.installmentsMinCentsValue || 5000)))
  }

  installmentCount() {
    return this.hasInstallmentsCountTarget ? parseInt(this.installmentsCountTarget.value, 10) : 0
  }

  installmentRows(total, count) {
    if (!(count >= 2)) return null
    const base = Math.floor(total / count / 100) * 100
    const start = this.todayValue ? new Date(`${this.todayValue}T12:00:00`) : new Date()
    return Array.from({ length: count }, (_, i) => ({
      cents: i === 0 ? total - base * (count - 1) : base,
      date: this.addMonths(start, i),
    }))
  }

  // Comme `Date#>>` en Ruby : le 31 janvier + 1 mois = le dernier jour de février.
  addMonths(date, months) {
    const day = date.getDate()
    const target = new Date(date.getFullYear(), date.getMonth() + months, 1, 12)
    const last = new Date(target.getFullYear(), target.getMonth() + 1, 0).getDate()
    target.setDate(Math.min(day, last))
    return target
  }

  formatDate(date) {
    return date.toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" })
  }

  renderInstallments() {
    if (!this.hasInstallmentsOptionTarget) return
    const total = this.totalCentsFor(false)
    const max = this.maxInstallments(total)
    const possible = max >= 2
    const radio = this.installmentsOptionTarget.querySelector("input[type='radio']")
    this.installmentsOptionTarget.hidden = !possible
    if (!possible && radio?.checked) {
      radio.checked = false
      const full = this.element.querySelector("input[name='participant[payment_type]'][value='full']")
      if (full) full.checked = true
    }

    if (this.hasInstallmentsCountTarget) {
      Array.from(this.installmentsCountTarget.options).forEach((o) => {
        o.disabled = o.hidden = parseInt(o.value, 10) > max
      })
      if (possible && this.installmentCount() > max) this.installmentsCountTarget.value = String(max)
    }
    if (this.hasInstallmentsLimitTarget) {
      this.installmentsLimitTarget.hidden = max >= (this.installmentsMaxValue || 6)
      this.installmentsLimitTarget.textContent = this.installmentsLimitValue.replace("%{count}", max)
    }
    if (this.hasInstallmentsFromTarget) {
      const lowest = possible ? this.installmentRows(total, max)[max - 1].cents : 0
      this.installmentsFromTarget.textContent = possible ? this.installmentsFromValue.replace("%{amount}", this.formatEur(lowest)) : ""
    }

    const chosen = possible && this.installmentsChosen()
    if (this.hasInstallmentsPanelTarget) this.installmentsPanelTarget.hidden = !chosen
    if (this.hasInstallmentsCommitmentTarget) this.installmentsCommitmentTarget.required = chosen
    if (this.hasInstallmentsCommitmentTextTarget) {
      this.installmentsCommitmentTextTarget.textContent = this.installmentsCommitmentValue.replace("%{amount}", this.formatEur(total))
    }
    this.toggleTransfer(chosen)
    if (!chosen) return

    const rows = this.installmentRows(total, this.installmentCount())
    if (this.hasInstallmentsCalendarTarget && rows) {
      this.installmentsCalendarTarget.replaceChildren(...rows.map((row, i) => {
        const li = document.createElement("li")
        li.className = "flex items-baseline justify-between gap-3 py-1.5"
        li.dataset.testid = "installment-row"
        const when = document.createElement("span")
        when.className = i === 0 ? "font-medium text-loam-900" : "text-loam-700"
        when.textContent = i === 0 ? this.todayLabelValue : this.formatDate(row.date)
        const amount = document.createElement("span")
        amount.className = "tabular-nums font-medium text-loam-900"
        amount.textContent = this.formatEur(row.cents)
        li.append(when, amount)
        return li
      }))
    }
    if (this.hasInstallmentsTotalTarget) this.installmentsTotalTarget.textContent = this.formatEur(total)
  }

  // Le virement ne laisse rien à prélever ensuite : il disparaît quand on étale.
  toggleTransfer(installments) {
    this.methodOptionTargets.forEach((label) => {
      if (label.dataset.method !== "transfer") return
      label.hidden = installments
      const radio = label.querySelector("input[type='radio']")
      if (installments && radio?.checked) {
        radio.checked = false
        const fallback = this.methodRadioTargets.find((r) => r.value === "bancontact")
        if (fallback) fallback.checked = true
      }
    })
    if (this.hasMethodGridTarget) {
      this.methodGridTarget.classList.toggle("sm:grid-cols-3", !installments)
      this.methodGridTarget.classList.toggle("sm:grid-cols-2", installments)
    }
  }

  totalCents() {
    const deposit = this.element.querySelector("input[name='participant[payment_type]']:checked")?.value === "deposit"
    return this.totalCentsFor(deposit)
  }

  // Le tarif est un choix UNIQUE (catégorie ou pack) : le total = l'option cochée.
  totalCentsFor(deposit) {
    const chosen = this.element.querySelector("input[name='participant[pricing]']:checked")
    return chosen ? this.priceOf(chosen, deposit) : 0
  }

  // Montre le bloc « accompagnant·e·s » du pack multi-personnes sélectionné ; les
  // champs des blocs cachés sont désactivés (non soumis) et le nom devient requis
  // quand le bloc est actif.
  toggleCompanions() {
    const chosen = this.element.querySelector("input[name='participant[pricing]']:checked")
    const packId = chosen?.value?.startsWith("pack-") ? chosen.value.slice(5) : null
    this.companionsTargets.forEach((el) => {
      const active = el.dataset.packId === packId
      el.hidden = !active
      el.querySelectorAll("input").forEach((input) => {
        input.disabled = !active
        if (input.type === "text") input.required = active
      })
    })
  }

  // Avec un code promo, l'intégral est réduit ; l'acompte reste l'acompte (c'est
  // le solde qui baisse), sauf s'il dépasse le prix réduit.
  priceOf(input, deposit) {
    const price = parseInt(input.dataset.priceCents || "0", 10)
    const dep = parseInt(input.dataset.depositCents || "0", 10)
    const full = price - this.discountFor(price)
    return deposit && dep > 0 ? Math.min(dep, full) : full
  }

  formatEur(cents) {
    const euros = (cents / 100).toFixed(2).replace(".", ",")
    return `${euros} €`
  }

  // Bloque la soumission si le téléphone est invalide (le navigateur affiche le
  // message), puis désactive le bouton (anti double-clic — le formulaire est hors
  // Turbo pour pouvoir rediriger vers Stripe, donc pas de désactivation automatique).
  submit(event) {
    this.validatePhone()
    if (this.hasPhoneTarget && !this.phoneTarget.checkValidity()) {
      event.preventDefault()
      this.phoneTarget.reportValidity()
      return
    }
    if (this.hasSubmitTarget) setTimeout(() => { this.submitTarget.disabled = true }, 0)
  }
}
