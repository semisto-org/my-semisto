# v2 : les EXERCICES d'une structure en React (`/app/administration/fiscal-years`),
# tels que l'écran v1 `Administratio::FiscalYearsController` les montre : la
# liste (créée à la demande, années civiles), puis la fiche d'un exercice dans
# le tiroir : bilan (figé s'il est clôturé), contrôles avant clôture, comptes
# annuels et leur PDF, annexe, approbation par l'AG, clôture et réouverture,
# journal. Tout le calcul vit dans `FiscalYearReport`, tout le geste dans
# `FiscalYear` : la vue ne fait que lire et nommer.
#
# Les gestes (`gestures`) suivent la v1 : clôturer, rouvrir, compléter l'annexe
# et inscrire l'approbation sont réservés aux admins du hub.
class Administratio::FiscalYearsView
  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
  EXPENSES_V2 = "/app/administration/expenses".freeze
  REVENUES_V2 = "/app/administration/revenues".freeze
  TRANSACTIONS_V2 = "/app/administration/transactions".freeze

  attr_reader :hub, :structure, :admin

  # `admin` : la personne est admin du hub (lu par le contrôleur, comme
  # `require_api_admin!`) ; seuls les admins se voient proposer les gestes.
  def initialize(hub:, structure:, admin:)
    @hub, @structure, @admin = hub, structure, admin
  end

  # La liste, du plus récent au plus ancien : chiffres (figés s'il est
  # clôturé) et état.
  def as_json(*)
    {
      structure: { id: structure.id, name: structure.name },
      subtitle: t("subtitle", structure: structure.name),
      help: t("index_hint"),
      admin: admin,
      fiscal_years: FiscalYear.ensure_for(structure).reverse.map { |fy| row(fy) }
    }
  end

  def row(fy)
    figures = fy.closed? ? fy.closing : fy.report.then { |r| { "revenues_cents" => r.revenues_cents, "expenses_cents" => r.expenses_cents, "result_cents" => r.result_cents } }
    {
      id: fy.id,
      label: t("year_title", label: fy.label),
      period: t("period", from: I18n.l(fy.starts_on, format: :long), to: I18n.l(fy.ends_on, format: :long)),
      year: fy.starts_on.year,
      state: state(fy),
      revenues_cents: figures["revenues_cents"].to_i,
      expenses_cents: figures["expenses_cents"].to_i,
      result_cents: figures["result_cents"].to_i
    }
  end

  # La fiche du tiroir.
  def record_sheet(fy)
    report = fy.report
    summary = fy.closed? ? fy.closing : report.to_snapshot
    legal = fy.legal
    previous = fy.previous
    row(fy).merge(
      structure: { id: fy.structure_id, name: fy.structure.name },
      closing: closing(fy),
      base: t("basis.#{summary['basis']}"),
      figures: {
        revenues_cents: summary["revenues_cents"].to_i,
        expenses_cents: summary["expenses_cents"].to_i,
        result_cents: summary["result_cents"].to_i,
        treasury_cents: Array(summary["treasury"]).sum { |a| a["closing_cents"].to_i },
        treasury_on: t("kpis.treasury_hint", date: I18n.l(fy.ends_on, format: :long))
      },
      checks: fy.closed? ? nil : report.checks.map { |c| check(fy, c) },
      cloturable: fy.open? && report.closable?,
      categories: {
        revenues: Array(summary["revenues_by_category"]).map { |r| { category: r["category"].presence || t("no_category"), cents: r["cents"].to_i } },
        expenses: Array(summary["expenses_by_category"]).map { |r| { category: r["category"].presence || t("no_category"), cents: r["cents"].to_i } }
      },
      treasury: {
        opening_on: t("treasury.opening", date: I18n.l(fy.starts_on)),
        closing_on: t("treasury.closing", date: I18n.l(fy.ends_on)),
        accounts: Array(summary["treasury"]).map do |a|
          { name: a["name"], opening_cents: a["opening_cents"].to_i, entries_cents: a["in_cents"].to_i,
            outputs_cents: a["out_cents"].to_i, closing_cents: a["closing_cents"].to_i }
        end
      },
      debts_title: t("debts_title", date: I18n.l(fy.ends_on, format: :long)),
      debts: open_records(fy, summary["debts"], :debts, "expense"),
      receivables: open_records(fy, summary["receivables"], :receivables, "revenue"),
      records: %w[expenses revenues].map do |kind|
        span = summary.dig("pieces", kind) || {}
        text = I18n.t("administratio.fiscal_years.pieces_count", count: span["count"].to_i)
        text += " #{t('pieces_span', first: span['first'], last: span['last'])}" if span["first"].present?
        { label: t("kpis.#{kind}"), text: text }
      end,
      annual_accounts: annual_accounts(fy, legal, previous),
      annex: annex(fy, legal),
      approval: approval(fy),
      gestures: {
        close: admin && fy.open?,
        reopen: admin && fy.closed?,
        annex: admin && fy.open?,
        approval: admin && fy.closed?
      },
      confirmations: {
        close: t("close_confirm", label: fy.label, structure: fy.structure.name),
        reopen: t("reopen_confirm", label: fy.label)
      },
      journal: Administratio::RecordJournal.rows(fy)
    )
  end

  private

  def t(key, **args) = I18n.t("administratio.fiscal_years.#{key}", **args)

  def state(fy)
    key = fy.closed? ? "closed" : (fy.over? ? "to_close" : "current")
    { key: key, label: t("states.#{key}") }
  end

  def closing(fy)
    return nil unless fy.closed?
    bucket = fy.closing.to_h["journal_seal"]
    {
      text: t("closed_banner", date: I18n.l(fy.closed_at, format: "%d/%m/%Y à %H:%M"),
                                name: fy.closing["closed_by"].presence || fy.closed_by&.full_name || "?"),
      effect: t("closed_effect"),
      seal: bucket && t("seal", sequence: bucket["sequence"], hash: bucket["entry_hash"].to_s.first(12))
    }
  end

  def check(fy, check)
    {
      key: check.key.to_s,
      blocking: check.blocking?,
      level: t("levels.#{check.level}"),
      label: t("checks.#{check.key}", label: fy.previous&.label),
      help: t("check_hints.#{check.key}"),
      number: check.count,
      elements: check.items.map { |item| element(fy, item) },
      plus: check.count > check.items.size ? t("more", count: check.count - check.items.size) : nil
    }
  end

  # Une pièce, un mouvement ou un exercice cité par un contrôle, avec son lien
  # dans l'écran v2 qui l'ouvre.
  def element(fy, item)
    case item
    when Expense
      { label: item.name.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.record_date, item.total_incl_vat_cents),
        url: v2(EXPENSES_V2, fy, record: item.id) }
    when Revenue
      { label: item.name.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.record_date, item.total_incl_vat_cents),
        url: v2(REVENUES_V2, fy, record: item.id) }
    when Transaction
      { label: item.counterpart.presence || item.memo.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.date, item.amount_cents),
        url: v2(TRANSACTIONS_V2, fy, record: item.id) }
    when FiscalYear
      { label: t("year_title", label: item.label), detail: nil, fiscal_year_id: item.id, url: nil }
    end
  end

  def detail(date, cents) = [ (I18n.l(date) if date), H.eur_cents(cents) ].compact.join(" · ")

  def v2(base, fy, **args)
    "#{base}?#{{ structure_id: fy.structure_id, fiscal_year: fy.starts_on.year }.merge(args).to_query}"
  end

  def open_records(fy, block, key, kind)
    block = block.to_h
    items = Array(block["items"])
    {
      title: I18n.t("administratio.fiscal_years.#{key}", count: block["count"].to_i),
      help: t("#{key}_hint"),
      total_cents: block["total_cents"].to_i,
      elements: items.map do |i|
        year = i["date"].present? ? Date.parse(i["date"]).year : fy.starts_on.year
        { id: i["id"], reference: i["reference"], label: i["name"].presence || I18n.t("administratio.tva.untitled"), party: i["party"].presence,
          total_cents: i["total_cents"].to_i,
          url: "#{kind == 'expense' ? EXPENSES_V2 : REVENUES_V2}?#{{ structure_id: fy.structure_id, fiscal_year: year, record: i['id'] }.to_query}" }
      end,
      plus: block["count"].to_i > items.size ? t("more", count: block["count"].to_i - items.size) : nil
    }
  end

  # L'état des recettes et dépenses au modèle légal, l'exercice précédent en
  # regard, et l'état du patrimoine ; le PDF (rendu par Rails, nouvel onglet).
  def annual_accounts(fy, legal, previous)
    before = previous&.legal
    states = [ [ "expenses", Expense::LEGAL_RUBRICS ], [ "revenues", Revenue::LEGAL_RUBRICS ] ].map do |kind, sections|
      {
        key: kind,
        label: t("pdf.#{kind}"),
        rows: sections.map do |r|
          { label: t("pdf.rubrics.#{r}"), cents: legal.dig(kind, r).to_i, previous_cents: before && before.dig(kind, r).to_i }
        end,
        total: { label: t("pdf.total_#{kind}"), cents: legal[kind].to_h.values.sum, previous_cents: before && before[kind].to_h.values.sum }
      }
    end
    {
      help: t("legal_hint"),
      columns: { fiscal_year: fy.label, previous: before && previous.label },
      states: states,
      sections_help: t("revenue_rubrics_hint"),
      patrimoine: [ [ "avoirs", FiscalYearReport::AVOIRS ], [ "dettes", FiscalYearReport::DEBTS ] ].map do |side, keys|
        values = legal.dig("patrimoine", side) || {}
        {
          key: side,
          label: "#{t("pdf.#{side}")} au #{I18n.l(fy.ends_on)}",
          total_cents: values.values.sum(&:to_i),
          rows: keys.reject { |k| values[k].to_i.zero? }.map { |k| { label: t("pdf.patrimoine_items.#{k}"), cents: values[k].to_i } }
        }
      end,
      pdf: { label: fy.closed? ? t("download_pdf") : t("download_draft"), url: PATHS.accounts_administratio_fiscal_year_path(fy) }
    }
  end

  # L'annexe telle que le formulaire la saisit : les postes du patrimoine
  # (calculés, ou saisis en euros), puis les trois textes.
  def annex(fy, legal)
    manual = fy.annex_assets
    subsidies = fy.open? ? Subsidy.annex_lines(fy.structure, fy.ends_on) : []
    rights = fy.annex.to_h["droits_engagements"].presence
    {
      title: t("annex_title", label: fy.label),
      frozen: fy.closed?,
      amount_to: t("annex_amount_hint", date: I18n.l(fy.ends_on, format: :long)),
      patrimoine: [ [ "avoirs", FiscalYearReport::AVOIRS ], [ "dettes", FiscalYearReport::DEBTS ] ].map do |side, keys|
        {
          key: side,
          label: t("pdf.#{side}"),
          line_items: keys.map do |k|
            computed = FiscalYearReport::COMPUTED.include?(k)
            { key: k, label: t("pdf.patrimoine_items.#{k}"), computed: computed,
              cents: computed ? legal.dig("patrimoine", side, k).to_i : manual[k].to_i }
          end
        }
      end,
      texts: [
        { key: "regles_evaluation", label: t("annex.fields.regles_evaluation"), value: fy.regles_evaluation, help: nil },
        { key: "droits_engagements", label: t("annex.fields.droits_engagements"), value: rights || subsidies.join("\n").presence,
          help: [ t("annex.fields.droits_engagements_hint"), (t("annex.fields.droits_engagements_subsidies") if rights.nil? && subsidies.any?) ].compact.join(" ") },
        { key: "informations", label: t("annex.fields.informations"), value: fy.annex.to_h["informations"], help: nil }
      ]
    }
  end

  # L'approbation par l'AG (six mois), la décharge, le dépôt au greffe (trente jours).
  def approval(fy)
    step = fy.approval_stage
    assemblies = hub.general_assemblies.where(structure: fy.structure).where("held_on > ?", fy.ends_on).order(:held_on)
    {
      step: step.to_s,
      overdue: fy.approval_late?,
      text: t("approval_stage.#{step}",
               due: I18n.l(fy.approval_due_on, format: :long),
               filing_due: (I18n.l(fy.filing_due_on, format: :long) if fy.filing_due_on),
               assembly: (I18n.l(fy.approved_by_assembly.held_on, format: :long) if fy.approved_by_assembly),
               filed: (I18n.l(fy.filed_on, format: :long) if fy.filed_on)),
      waiver: fy.approved? ? (fy.discharge_granted? ? t("discharge_granted") : t("discharge_missing")) : nil,
      help: t("approval_hint"),
      assembly_id: fy.approved_by_assembly_id,
      waiver_granted: fy.discharge_granted?,
      submitted_on: fy.filed_on&.iso8601,
      assemblies: assemblies.map do |a|
        { key: a.id.to_s, label: a.display_title || I18n.t("administratio.governance.assembly_of", date: I18n.l(a.held_on)) }
      end,
      new_assembly: Administratio::ReactLinks.new_assembly(structure_id: fy.structure_id)
    }
  end
end
