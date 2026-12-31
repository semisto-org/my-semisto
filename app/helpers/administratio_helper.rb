# Administratio (finances) — présentation monétaire (format FR) et rendu des montants
# signés du grand livre (entrée verte / sortie rouge).
module AdministratioHelper
  # Le lien d'une échéance (`AdministrativeCalendar`) : un exercice s'ouvre dans
  # l'écran v2 des Exercices (sa fiche dans le tiroir), le budget de l'année dans
  # l'écran v2 du Budget, le reste dans son écran v1.
  def deadline_link_path(link)
    route, *args = link
    if route == :administratio_fiscal_year_path && args.first.is_a?(FiscalYear)
      fy = args.first
      return "/app/administration/fiscal-years?#{{ structure_id: fy.structure_id, record: fy.id }.to_query}"
    end
    if route == :administratio_subsidy_path && args.first.is_a?(Subsidy)
      subsidy = args.first
      return "/app/administration/subsidies?#{{ structure_id: subsidy.structure_id, record: subsidy.id }.to_query}"
    end
    if route == :administratio_budget_path && args.first.is_a?(Hash)
      p = args.first
      return "/app/administration/budget?#{{ structure_id: p[:structure_id], year: p[:year] }.compact.to_query}"
    end
    if route == :administratio_governance_path && args.first.is_a?(Hash)
      return "/app/administration/governance?#{args.first.slice(:structure_id).compact.to_query}"
    end
    send(route, *args)
  end

  # Cents entiers → « 1 234,56 € » (format belge/FR). nil → « — ».
  def eur_cents(cents)
    return "–" if cents.nil?
    number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u", precision: 2)
  end

  # Priorité 6 — un montant de budget dans son champ : « 1200 » ou « 1200,50 »,
  # milliers séparés d'une espace, que la relecture (`clamped_amount`) ignore.
  def budget_euros(cents)
    euros = cents.to_i / 100.0
    number_with_precision(euros, precision: (euros % 1).zero? ? 0 : 2, separator: ",", delimiter: " ")
  end

  # Administratif façon Stripe, PR 2 — la petite courbe d'un indicateur de
  # l'accueil, rendue côté serveur (une polyligne, aucune bibliothèque). Rien
  # tant que moins de deux mois portent une valeur : une courbe sur un seul
  # point ne raconte rien.
  def administratio_sparkline(series, testid: nil)
    return if series.blank? || series.count { |v| !v.zero? } < 2
    min, max = series.minmax
    extent = (max - min).nonzero? || 1
    no = series.size > 1 ? 120.0 / (series.size - 1) : 0
    points = series.each_with_index.map { |v, i| "#{(i * no).round(1)},#{(30 - (v - min) * 28.0 / extent).round(1)}" }.join(" ")
    tag.svg(viewBox: "0 0 120 32", preserveAspectRatio: "none", class: "mt-3 h-8 w-full text-adm", aria: { hidden: true },
            data: { testid: testid }) do
      tag.polyline(fill: "none", stroke: "currentColor", "stroke-width": "1.5", "vector-effect": "non-scaling-stroke", points: points)
    end
  end

  # L'écart d'un indicateur à la même période de l'an passé (rien sans base).
  # `inverse` : pour les dépenses, une hausse est une mauvaise nouvelle.
  def administratio_delta(pct, year, inverse: false)
    return if pct.nil?
    voucher = inverse ? pct <= 0 : pct >= 0
    tag.p(t("administratio.accueil.kpis.delta", signed: (pct.negative? ? "−" : "+"), pct: pct.abs, year: year),
          class: "mt-1 text-xs font-semibold #{voucher ? "text-feuille-700" : "text-danger-600"}")
  end

  # Solde : grand nombre teinté (rouge si négatif). Renvoie [texte, classe_couleur].
  def balance_display(cents)
    [ eur_cents(cents), cents.to_i.negative? ? "text-danger-600" : "text-loam-900" ]
  end

  # Badge de statut d'une dépense (planifiée → payée). [classes, libellé].
  EXPENSE_STATUS_BADGE = {
    "planned"           => "bg-loam-100 text-loam-500 ring-loam-200",
    "processing"        => "bg-humus-50 text-humus-600 ring-humus-200",
    "ready_for_payment" => "bg-brand-50 text-brand-600 ring-brand-200",
    "paid"              => "bg-success-50 text-success-700 ring-success-100"
  }.freeze

  def expense_status_badge(status)
    classes = EXPENSE_STATUS_BADGE[status.to_s] || EXPENSE_STATUS_BADGE["processing"]
    [ classes, t("administratio.expenses.status_label.#{status}", default: status.to_s.humanize) ]
  end

  # Badge de statut d'une recette (brouillon → encaissée). [classes, libellé].
  REVENUE_STATUS_BADGE = {
    "draft"     => "bg-loam-100 text-loam-500 ring-loam-200",
    "confirmed" => "bg-brand-50 text-brand-600 ring-brand-200",
    "received"  => "bg-success-50 text-success-700 ring-success-100"
  }.freeze

  def revenue_status_badge(status)
    classes = REVENUE_STATUS_BADGE[status.to_s] || REVENUE_STATUS_BADGE["draft"]
    [ classes, t("administratio.revenues.status_label.#{status}", default: status.to_s.humanize) ]
  end

  # Libellé d'un taux de TVA (« 21 % », « Exonéré », « Intracom », « TVA non déductible »).
  def vat_rate_label(rate)
    %w[exempt intracom non_deductible].include?(rate.to_s) ? t("administratio.expenses.vat_label.#{rate}", default: rate.to_s.humanize) : "#{rate} %"
  end

  # #404 — colonne « Taux TVA » des listes. Mono-taux : le libellé tel quel.
  # Multi-taux : les taux DISTINCTS des lignes, compacts et croissants (« 6 + 21 % »),
  # les taux sans pourcentage (exonéré, intracom) ajoutés en toutes lettres.
  # `document.lines` doit être préchargé par le contrôleur (zéro N+1).
  def vat_rate_cell(document)
    return vat_rate_label(document.vat_rate) unless document.vat_rate == Expense::MULTI_RATE
    numeric, other = document.lines.map(&:vat_rate).uniq.partition { |r| r.to_s.match?(/\A\d+([.,]\d+)?\z/) }
    parts = []
    parts << "#{numeric.sort_by { |r| r.to_s.tr(",", ".").to_f }.join(" + ")} %" if numeric.any?
    parts.concat(other.sort.map { |r| vat_rate_label(r) })
    parts.join(" + ").presence || t("administratio.filters.vat_multi")
  end

  # #404 — état de rapprochement d'une pièce : [classe_couleur, titre, compteur].
  # Même grammaire de couleur que l'icône justificatif (lichen attaché / loam absent),
  # pour que les deux colonnes se lisent d'un même coup d'œil.
  def reconcile_icon_state(count)
    if count.to_i.positive?
      [ "text-lichen-600", t("administratio.filters.reconciled_yes", count: count.to_i), count.to_i ]
    else
      [ "text-loam-200", t("administratio.filters.reconciled_no"), 0 ]
    end
  end

  # Options de taux TVA pour un select : la config du hub de l'objet (ISC-222 —
  # configurables par hub, plus de liste pays en dur). Une dépense propose en plus
  # « TVA non déductible ».
  def vat_rate_options_for(record)
    hub = record.try(:hub) || current_hub
    options = record.is_a?(Expense) || record.is_a?(ExpenseLine) ? hub.expense_vat_rate_options : hub.vat_rate_options
    options.map { |r| [ vat_rate_label(r), r ] }
  end

  # Badge du type d'adhésion (Epic #355 — P2). [classes, libellé].
  MEMBERSHIP_TYPE_BADGE = {
    "adherent" => "bg-brand-50 text-brand-600 ring-brand-200",
    "effectif" => "bg-lichen-100 text-lichen-700 ring-lichen-200"
  }.freeze

  def membership_type_badge(type)
    classes = MEMBERSHIP_TYPE_BADGE[type.to_s] || MEMBERSHIP_TYPE_BADGE["adherent"]
    [ classes, t("administratio.members.type_label.#{type}", default: type.to_s.humanize) ]
  end

  # Badge du statut de cotisation d'une adhésion (dérivé — Epic #355, P2).
  # [classes, libellé] ; « en ordre » précise la date de fin de couverture.
  FEE_STATUS_BADGE = {
    "current" => "bg-success-50 text-success-700 ring-success-100",
    "offered" => "bg-lichen-100 text-lichen-700 ring-lichen-200",
    "pending" => "bg-brand-50 text-brand-600 ring-brand-200",
    "overdue" => "bg-humus-50 text-humus-600 ring-humus-200",
    "none"    => "bg-loam-100 text-loam-500 ring-loam-200"
  }.freeze

  def fee_status_badge(enrollment)
    status = enrollment.fee_status.to_s
    classes = FEE_STATUS_BADGE[status] || FEE_STATUS_BADGE["none"]
    label =
      if %w[current offered].include?(status)
        t("administratio.members.fee_status_label.#{status}", date: l(enrollment.paid_through, format: "%-d %b %Y"))
      else
        t("administratio.members.fee_status_label.#{status}")
      end
    [ classes, label ]
  end

  # Montant d'un mouvement, signé et teinté (crédit vert / débit rouge).
  def tx_amount(transaction) = signed_amount(transaction.amount_cents)

  # Priorité 7 — le résultat d'un import CODA : « 6 créés · 1 reconnu · 0 déjà là ».
  def coda_import_result(import)
    [ t("administratio.coda_imports.result_created", count: import.created_count),
      t("administratio.coda_imports.result_adopted", count: import.adopted_count),
      t("administratio.coda_imports.result_skipped", count: import.skipped_count) ].join(" · ")
  end

  # Un montant signé, coloré : « +12,50 € » en vert, « −8,00 € » en rouge.
  def signed_amount(cents)
    cents = cents.to_i
    sign  = cents.positive? ? "+" : (cents.negative? ? "−" : "")
    color = cents.positive? ? "text-feuille-600" : (cents.negative? ? "text-danger-600" : "text-loam-400")
    tag.span("#{sign}#{eur_cents(cents.abs)}", class: "font-semibold tabular-nums #{color}")
  end

  # Le logo d'un compte de trésorerie, en tuile carrée : la marque quand on la
  # reconnaît au nom (ou à l'IBAN), une icône de pièces pour la caisse, sinon
  # les initiales du compte. Logos dessinés ici, en SVG local — même parti pris
  # que `LinkPreviewsHelper` : reconnaissables à leur couleur et à leur glyphe,
  # sans rien charger d'ailleurs. Ajouter une banque = une entrée dans
  # ACCOUNT_LOGOS (le motif est cherché dans « nom IBAN », sans casse).
  ACCOUNT_LOGOS = {
    "stripe" => { reason: /stripe/i, background: "#635bff",
                  glyph: '<path d="M12.6 9.6c-1.1-.4-1.7-.7-1.7-1.2 0-.4.4-.7 1-.7 1.1 0 2.3.4 3.1.9V5.9a8 8 0 0 0-3.1-.6c-2.5 0-4.2 1.3-4.2 3.5 0 3.4 4.6 2.9 4.6 4.3 0 .5-.5.7-1.1.7-1 0-2.4-.4-3.4-1v2.8c1.2.5 2.4.7 3.4.7 2.6 0 4.4-1.3 4.4-3.5 0-3.7-4.6-3-4.6-4.4z" fill="#fff" transform="translate(0 1.3)"/>' },
    "triodos" => { reason: /triodos/i, background: "#00826d",
                   glyph: '<path d="M6.5 7h11M12 7v11" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/><circle cx="17.5" cy="16.5" r="1.6" fill="#b8e986"/>' },
    "belfius" => { reason: /belfius/i, background: "#c30045", letters: "b" },
    "ing" => { reason: /\bING\b/, background: "#ff6200", letters: "ING" },
    "kbc" => { reason: /\bkbc\b/i, background: "#00aeef", letters: "KBC" },
    "bnp" => { reason: /bnp|fortis/i, background: "#00915a", letters: "BNP" },
    "paypal" => { reason: /paypal/i, background: "#003087", letters: "P" }
  }.freeze

  def account_logo_key(cash_account)
    return if cash_account.nil?
    return "caisse" if cash_account.cash_register?
    target = "#{cash_account.name} #{cash_account.iban}"
    ACCOUNT_LOGOS.find { |_, l| l[:reason].match?(target) }&.first
  end

  def account_logo(cash_account, css: "h-5 w-5")
    return if cash_account.nil?
    key = account_logo_key(cash_account)
    logo = ACCOUNT_LOGOS[key]
    shape = if key == "caisse"
      '<rect width="24" height="24" rx="6" fill="#efe9df"/>' \
        '<g fill="none" stroke="#6b5a45" stroke-width="1.6"><ellipse cx="10" cy="9" rx="4.5" ry="2"/>' \
        '<path d="M5.5 9v3c0 1.1 2 2 4.5 2s4.5-.9 4.5-2V9M5.5 12v3c0 1.1 2 2 4.5 2s4.5-.9 4.5-2v-3"/>' \
        '<path d="M14.5 13.2c.5-.1 1-.2 1.5-.2 2.5 0 4.5.9 4.5 2v3c0 1.1-2 2-4.5 2-1.4 0-2.6-.3-3.4-.7"/></g>'
    elsif logo
      content = logo[:glyph] || account_logo_letters(logo[:letters], "#fff")
      %(<rect width="24" height="24" rx="6" fill="#{logo[:background]}"/>) + content
    else
      initials = cash_account.name.to_s.scan(/[[:alnum:]]+/).first(2).map { |m| m[0] }.join.upcase.presence || "?"
      '<rect width="24" height="24" rx="6" fill="#e9e4dc"/>' + account_logo_letters(initials, "#5c4f3f")
    end
    tag.svg(shape.html_safe, viewBox: "0 0 24 24", class: "flex-none #{css}", role: "img",
            aria: { label: cash_account.name }, data: { testid: "compte-logo", logo: key || "initiales" })
  end

  # La date d'un mouvement en petit calendrier : le mois sur une bande rouge,
  # le jour en grand dessous, l'année en petit (une pièce peut être soldée par
  # un mouvement d'une autre année — elle ne doit pas disparaître).
  def calendar_date(date)
    return if date.nil?
    month = I18n.l(date, format: "%b").delete(".")
    tag.span(class: "flex w-10 flex-none flex-col overflow-hidden rounded-md bg-white text-center ring-1 ring-inset ring-loam-200 shadow-sm",
             title: I18n.l(date, format: :long), data: { testid: "calendrier-date" }) do
      safe_join([
        tag.span(month, class: "bg-danger-500 text-xs font-bold uppercase leading-4 tracking-wide text-white"),
        tag.span(date.day, class: "pt-0.5 text-base font-bold leading-5 tabular-nums text-loam-900"),
        tag.span(date.year, class: "pb-0.5 text-xs leading-4 tabular-nums text-loam-500")
      ])
    end
  end

  private

  def account_logo_letters(letters, color)
    size = { 1 => 13, 2 => 10 }.fetch(letters.size, 7.5)
    %(<text x="12" y="12" dy=".35em" text-anchor="middle" font-family="Lato, system-ui, sans-serif" font-weight="800" ) +
      %(font-size="#{size}" fill="#{color}">#{ERB::Util.html_escape(letters)}</text>)
  end
end
