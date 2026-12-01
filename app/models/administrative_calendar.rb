# Administratio — L'ÉCHÉANCIER ADMINISTRATIF d'une structure pour un exercice
# (Michael, 2026-10-29). Les obligations d'une ASBL belge qui découlent de
# l'exercice N, dans l'ordre de leurs dates, chacune « à faire », « faite » ou
# « sans objet ». Lecture pure : rien ne s'écrit ici.
#
# Les obligations dépendent de la structure : une structure en franchise de TVA
# (la pépinière, Yggdrasil ASBL) n'a ni déclaration trimestrielle ni listing
# clients ; la publication au Moniteur n'existe que l'année où le conseil change ;
# un rapport de subside n'existe que si un subside en attend un.
#
# L'état se DÉDUIT des données dès qu'elles le savent (une déclaration TVA
# inscrite, l'AG qui a approuvé les comptes, le dépôt au greffe, la confirmation
# UBO, la publication d'un mandat, le rapport d'un subside rendu). Ce qu'elles ne
# savent pas (listing clients, impôt des personnes morales, taxe sur le
# patrimoine) se pose à la main dans `AdministrativeDeadline`, qui sert aussi à
# dire « sans objet » pour un exercice ou pour toujours, et à ajouter une
# échéance propre à la structure.
class AdministrativeCalendar
  # L'ordre est celui du catalogue affiché quand deux échéances tombent le même jour.
  KEYS = %w[
    vat_return client_listing patrimony_tax close_fiscal_year general_assembly budget_approval
    accounts_filing legal_entities_tax ubo_confirmation board_publication subsidy_report
  ].freeze
  # Ce qui ne dépend que du régime TVA de la structure.
  VAT_KEYS = %w[vat_return client_listing].freeze
  # Ce qu'on peut dire « sans objet pour cette structure », une fois pour toutes.
  EXCLUDABLE = (KEYS - %w[vat_return close_fiscal_year general_assembly accounts_filing subsidy_report]).freeze
  SOON = 30

  # `state` : :done, :not_applicable, :late, :soon (dans les 30 jours), :todo.
  # `source` : :data (déduit des données), :manual (posé à la main), nil.
  Item = Data.define(:key, :period, :title, :detail, :hint, :due_on, :state, :source, :done_on, :done_by,
                     :link, :record) do
    def done? = state == :done
    def not_applicable? = state == :not_applicable
    def open? = %i[late soon todo].include?(state)
    def custom? = key == AdministrativeDeadline::CUSTOM
    def id = custom? ? "custom-#{record.id}" : [ key, period.presence ].compact.join("-")
  end

  attr_reader :structure, :year, :today

  def initialize(structure, year, today: Date.current)
    @structure = structure
    @year = year.to_i
    @today = today
  end

  def hub = structure.hub
  def vat_liable? = !structure.franchise?

  # L'exercice qui commence l'année `year` (année civile à défaut).
  def fiscal_year
    return @fiscal_year if defined?(@fiscal_year)
    @fiscal_year = structure.fiscal_years.where("EXTRACT(YEAR FROM starts_on) = ?", year).first
  end

  def range = fiscal_year&.range || Date.new(year).all_year
  def ends_on = range.end

  def items
    @items ||= (catalogue_items + custom_items).sort_by { |i| [ i.due_on || Date.new(9999), KEYS.index(i.key) || KEYS.size, i.title ] }
  end

  # Les obligations qu'une décision a écartées pour la structure tout entière.
  def excluded_keys
    @excluded_keys ||= rows.select(&:always?).select { |r| r.status == "not_applicable" }.map(&:key).uniq & EXCLUDABLE
  end

  def counts
    @counts ||= {
      done: items.count(&:done?),
      open: items.count(&:open?),
      late: items.count { |i| i.state == :late },
      not_applicable: items.count(&:not_applicable?)
    }
  end

  def next_open = items.find(&:open?)

  # La part du travail faite, sur ce qui s'applique (« sans objet » ne compte pas).
  def progress
    total = counts[:done] + counts[:open]
    total.zero? ? 100 : (counts[:done] * 100.0 / total).round
  end

  private

  def rows
    @rows ||= AdministrativeDeadline.where(structure_id: structure.id, year: [ year, AdministrativeDeadline::ALWAYS ])
                                    .includes(:done_by).to_a
  end

  def manual_row(key, period)
    rows.find { |r| !r.custom? && r.year == year && r.key == key && r.period == period.to_s }
  end

  def catalogue_items
    keys = KEYS - excluded_keys
    keys -= VAT_KEYS unless vat_liable?
    keys.flat_map { |key| send("occurrences_#{key}").map { |o| build(key, o) } }
  end

  def custom_items
    rows.select { |r| r.custom? && r.year == year }.map do |row|
      Item.new(key: AdministrativeDeadline::CUSTOM, period: "", title: row.title, detail: row.notes.presence, hint: nil,
               due_on: row.due_on, state: state_for(row.status, row.due_on), source: :manual,
               done_on: row.done_on, done_by: row.done_by, link: nil, record: row)
    end
  end

  # Ce que dit la ligne posée à la main l'emporte sur l'absence de donnée ; un
  # fait que les données établissent l'emporte sur tout.
  def build(key, o)
    row = manual_row(key, o[:period])
    status, source, done_on, done_by =
      if o[:auto] == :done then [ "done", :data, o[:done_on], nil ]
      elsif row then [ row.status, :manual, row.done_on, row.done_by ]
      elsif o[:auto] == :not_applicable then [ "not_applicable", :data, nil, nil ]
      else [ "todo", nil, nil, nil ]
      end
    Item.new(key: key, period: o[:period].to_s,
             title: o[:title] || t("#{key}.title", **o.fetch(:vars, {})),
             detail: o[:detail], hint: t("#{key}.hint", default: ""),
             due_on: o[:due_on], state: state_for(status, o[:due_on]), source: source,
             done_on: done_on, done_by: done_by, link: o[:link], record: row)
  end

  def state_for(status, due_on)
    return :done if status == "done"
    return :not_applicable if status == "not_applicable"
    return :todo unless due_on
    return :late if due_on < today
    due_on <= today + SOON ? :soon : :todo
  end

  def t(key, **vars) = I18n.t("administratio.deadlines.catalogue.#{key}", **vars)

  # ── Le catalogue ─────────────────────────────────────────────────────────

  # La déclaration périodique, le 25 du mois qui suit chaque trimestre
  # (`VatReturn::Quarter#due_on`). Faite dès que le dépôt est inscrit.
  def occurrences_vat_return
    filed = hub.vat_declarations.where(structure_id: structure.id, year: year).index_by(&:quarter)
    (1..4).map do |n|
      q = VatReturn::Quarter.new(year, n)
      declaration = filed[n]
      detail = if declaration&.paid? then I18n.t("administratio.deadlines.detail.vat_paid", date: I18n.l(declaration.paid_on))
      elsif declaration&.to_pay? then I18n.t("administratio.deadlines.detail.vat_to_pay")
      end
      { period: "T#{n}", vars: { quarter: q.label }, due_on: q.due_on, auto: (:done if declaration),
        done_on: declaration&.filed_on, detail: detail,
        link: [ :administratio_tva_path, { quarter: q.key, structure_id: structure.id } ] }
    end
  end

  # Le listing annuel des clients assujettis, pour le 31 mars (`ClientListing`).
  def occurrences_client_listing
    listing = ClientListing.new(hub, year, structure: structure)
    [ { vars: { year: year }, due_on: listing.due_on,
        link: [ :listing_administratio_tva_path, { year: year, structure_id: structure.id } ] } ]
  end

  # La taxe annuelle sur le patrimoine des ASBL (taxe compensatoire des droits de
  # succession), sur le patrimoine au 1er janvier qui suit l'exercice, pour le
  # 31 mars. Sans objet sous 25 000 € : c'est à la personne de le dire.
  def occurrences_patrimony_tax
    [ { vars: { year: ends_on.year + 1 }, due_on: Date.new(ends_on.year + 1, 3, 31) } ]
  end

  # Le conseil arrête les comptes de l'exercice et le budget qu'il soumettra à
  # l'AG : dans My Semisto, c'est la clôture de l'exercice.
  def occurrences_close_fiscal_year
    closed = fiscal_year&.closed?
    [ { due_on: (ends_on + 5.months).end_of_month, auto: (:done if closed),
        done_on: (fiscal_year.closed_at&.to_date if closed),
        link: (fiscal_year && [ :administratio_fiscal_year_path, fiscal_year ]) } ]
  end

  # L'AG ordinaire approuve les comptes et donne décharge, dans les six mois de la
  # clôture (le 30 juin pour un exercice civil).
  def occurrences_general_assembly
    assembly = fiscal_year&.approved_by_assembly
    detail = if assembly
               I18n.t("administratio.deadlines.detail.#{fiscal_year.discharge_granted? ? "discharge_granted" : "discharge_missing"}")
    end
    [ { due_on: (ends_on + 6.months).end_of_month, auto: (:done if assembly), done_on: assembly&.held_on, detail: detail,
        link: (fiscal_year && [ :administratio_fiscal_year_path, fiscal_year ]) } ]
  end

  # Le budget de l'exercice suivant, voté par la même AG.
  def occurrences_budget_approval
    budget = Budget.find_by(structure_id: structure.id, year: year + 1)
    approved = budget&.approved?
    [ { vars: { year: year + 1 }, due_on: (ends_on + 6.months).end_of_month, auto: (:done if approved),
        done_on: (budget.approved_by_assembly&.held_on if approved),
        link: [ :administratio_budget_path, { structure_id: structure.id, year: year + 1 } ] } ]
  end

  # Le dépôt des comptes approuvés au greffe (petite ASBL) : dans les 30 jours de
  # l'approbation, au plus tard sept mois après la clôture.
  def occurrences_accounts_filing
    latest = (ends_on + 7.months).end_of_month
    held = fiscal_year&.approved_by_assembly&.held_on
    due = held ? [ held + 30, latest ].min : latest
    [ { due_on: due, auto: (:done if fiscal_year&.filed_on), done_on: fiscal_year&.filed_on,
        link: (fiscal_year && [ :administratio_fiscal_year_path, fiscal_year ]) } ]
  end

  # La déclaration à l'impôt des personnes morales (Biztax). Le SPF Finances en
  # fixe la date chaque année : le 30 septembre est un repère, pas une règle.
  def occurrences_legal_entities_tax
    [ { vars: { year: ends_on.year + 1 }, due_on: Date.new(ends_on.year + 1, 9, 30) } ]
  end

  # Le registre UBO se confirme une fois par an : un an après la confirmation
  # précédente, sinon avant la fin de l'exercice. Fait si confirmé pendant l'exercice.
  def occurrences_ubo_confirmation
    confirmed = structure.ubo_confirmed_on
    done = confirmed && range.cover?(confirmed)
    anniversary = confirmed && confirmed < range.begin ? confirmed + 1.year : nil
    due = anniversary && range.cover?(anniversary) ? anniversary : ends_on
    [ { due_on: due, auto: (:done if done), done_on: (confirmed if done),
        link: [ :administratio_governance_path, { structure_id: structure.id } ] } ]
  end

  # Un changement au conseil (nomination, fin de mandat) se dépose au greffe pour
  # publication au Moniteur belge dans les 30 jours. Sans changement pendant
  # l'exercice : sans objet. Fait quand chaque nomination est publiée ; une fin
  # de mandat seule ne porte pas de date de publication, elle se coche à la main.
  def occurrences_board_publication
    mandates = BoardMandate.where(structure_id: structure.id).to_a
    started = mandates.select { |m| range.cover?(m.starts_on) }
    ended = mandates.select { |m| m.ended_on && range.cover?(m.ended_on) }
    if started.empty? && ended.empty?
      return [ { due_on: nil, auto: :not_applicable, detail: I18n.t("administratio.deadlines.detail.board_unchanged"),
                 link: [ :administratio_governance_path, { structure_id: structure.id } ] } ]
    end
    last_change = (started.map(&:starts_on) + ended.map(&:ended_on)).max
    published = started.any? && ended.empty? && started.all?(&:published_on)
    names = (started + ended).map(&:full_name).uniq.to_sentence
    [ { due_on: last_change + BoardMandate::PUBLICATION_DELAY, auto: (:done if published),
        done_on: (started.map(&:published_on).max if published),
        detail: I18n.t("administratio.deadlines.detail.board_changes", names: names),
        link: [ :administratio_governance_path, { structure_id: structure.id } ] } ]
  end

  # Le rapport de justification de chaque subside qui en attend un pendant l'exercice.
  def occurrences_subsidy_report
    hub.subsidies.where(structure_id: structure.id, status: %w[granted closed], report_due_on: range).order(:report_due_on).map do |subsidy|
      { period: "subsidy-#{subsidy.id}", vars: { title: subsidy.title }, due_on: subsidy.report_due_on,
        auto: (:done if subsidy.reported_on), done_on: subsidy.reported_on, detail: subsidy.funder_label,
        link: [ :administratio_subsidy_path, subsidy ] }
    end
  end
end
