# v2 : les EXERCICES d'une structure en React (`/app/administration/fiscal-years`),
# tels que l'écran v1 `Administratio::FiscalYearsController` les montre : la
# liste (créée à la demande, années civiles), puis la fiche d'un exercice dans
# le tiroir : bilan (figé s'il est clôturé), contrôles avant clôture, comptes
# annuels et leur PDF, annexe, approbation par l'AG, clôture et réouverture,
# journal. Tout le calcul vit dans `FiscalYearReport`, tout le geste dans
# `FiscalYear` : la vue ne fait que lire et nommer.
#
# Les gestes (`gestes`) suivent la v1 : clôturer, rouvrir, compléter l'annexe
# et inscrire l'approbation sont réservés aux admins du hub.
class Administratio::ExercicesVue
  CHEMINS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
  DEPENSES_V2 = "/app/administration/expenses".freeze
  RECETTES_V2 = "/app/administration/revenues".freeze
  MOUVEMENTS_V2 = "/app/administration/transactions".freeze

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
      structure: { id: structure.id, nom: structure.name },
      sous_titre: t("subtitle", structure: structure.name),
      aide: t("index_hint"),
      admin: admin,
      exercices: FiscalYear.ensure_for(structure).reverse.map { |fy| ligne(fy) }
    }
  end

  def ligne(fy)
    figures = fy.closed? ? fy.closing : fy.report.then { |r| { "revenues_cents" => r.revenues_cents, "expenses_cents" => r.expenses_cents, "result_cents" => r.result_cents } }
    {
      id: fy.id,
      libelle: t("year_title", label: fy.label),
      periode: t("period", from: I18n.l(fy.starts_on, format: :long), to: I18n.l(fy.ends_on, format: :long)),
      annee: fy.starts_on.year,
      etat: etat(fy),
      recettes_cents: figures["revenues_cents"].to_i,
      depenses_cents: figures["expenses_cents"].to_i,
      resultat_cents: figures["result_cents"].to_i
    }
  end

  # La fiche du tiroir.
  def fiche(fy)
    report = fy.report
    summary = fy.closed? ? fy.closing : report.to_snapshot
    legal = fy.legal
    previous = fy.previous
    ligne(fy).merge(
      structure: { id: fy.structure_id, nom: fy.structure.name },
      cloture: cloture(fy),
      base: t("basis.#{summary['basis']}"),
      chiffres: {
        recettes_cents: summary["revenues_cents"].to_i,
        depenses_cents: summary["expenses_cents"].to_i,
        resultat_cents: summary["result_cents"].to_i,
        tresorerie_cents: Array(summary["treasury"]).sum { |a| a["closing_cents"].to_i },
        tresorerie_au: t("kpis.treasury_hint", date: I18n.l(fy.ends_on, format: :long))
      },
      controles: fy.closed? ? nil : report.checks.map { |c| controle(fy, c) },
      cloturable: fy.open? && report.closable?,
      categories: {
        recettes: Array(summary["revenues_by_category"]).map { |r| { categorie: r["category"].presence || t("no_category"), cents: r["cents"].to_i } },
        depenses: Array(summary["expenses_by_category"]).map { |r| { categorie: r["category"].presence || t("no_category"), cents: r["cents"].to_i } }
      },
      tresorerie: {
        ouverture_au: t("treasury.opening", date: I18n.l(fy.starts_on)),
        cloture_au: t("treasury.closing", date: I18n.l(fy.ends_on)),
        comptes: Array(summary["treasury"]).map do |a|
          { nom: a["name"], ouverture_cents: a["opening_cents"].to_i, entrees_cents: a["in_cents"].to_i,
            sorties_cents: a["out_cents"].to_i, cloture_cents: a["closing_cents"].to_i }
        end
      },
      dettes_titre: t("debts_title", date: I18n.l(fy.ends_on, format: :long)),
      dettes: pieces_ouvertes(fy, summary["debts"], :debts, "expense"),
      creances: pieces_ouvertes(fy, summary["receivables"], :receivables, "revenue"),
      pieces: %w[expenses revenues].map do |kind|
        span = summary.dig("pieces", kind) || {}
        text = I18n.t("administratio.fiscal_years.pieces_count", count: span["count"].to_i)
        text += " #{t('pieces_span', first: span['first'], last: span['last'])}" if span["first"].present?
        { libelle: t("kpis.#{kind}"), texte: text }
      end,
      comptes_annuels: comptes_annuels(fy, legal, previous),
      annexe: annexe(fy, legal),
      approbation: approbation(fy),
      gestes: {
        cloturer: admin && fy.open?,
        rouvrir: admin && fy.closed?,
        annexe: admin && fy.open?,
        approbation: admin && fy.closed?
      },
      confirmations: {
        cloturer: t("close_confirm", label: fy.label, structure: fy.structure.name),
        rouvrir: t("reopen_confirm", label: fy.label)
      },
      journal: Administratio::JournalDePiece.lignes(fy)
    )
  end

  private

  def t(key, **args) = I18n.t("administratio.fiscal_years.#{key}", **args)

  def etat(fy)
    key = fy.closed? ? "closed" : (fy.over? ? "to_close" : "current")
    { cle: key, libelle: t("states.#{key}") }
  end

  def cloture(fy)
    return nil unless fy.closed?
    bucket = fy.closing.to_h["journal_seal"]
    {
      texte: t("closed_banner", date: I18n.l(fy.closed_at, format: "%d/%m/%Y à %H:%M"),
                                name: fy.closing["closed_by"].presence || fy.closed_by&.full_name || "?"),
      effet: t("closed_effect"),
      sceau: bucket && t("seal", sequence: bucket["sequence"], hash: bucket["entry_hash"].to_s.first(12))
    }
  end

  def controle(fy, check)
    {
      cle: check.key.to_s,
      bloquant: check.blocking?,
      niveau: t("levels.#{check.level}"),
      libelle: t("checks.#{check.key}", label: fy.previous&.label),
      aide: t("check_hints.#{check.key}"),
      nombre: check.count,
      elements: check.items.map { |item| element(fy, item) },
      plus: check.count > check.items.size ? t("more", count: check.count - check.items.size) : nil
    }
  end

  # Une pièce, un mouvement ou un exercice cité par un contrôle, avec son lien
  # dans l'écran v2 qui l'ouvre.
  def element(fy, item)
    case item
    when Expense
      { libelle: item.name.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.piece_date, item.total_incl_vat_cents),
        url: v2(DEPENSES_V2, fy, record: item.id) }
    when Revenue
      { libelle: item.name.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.piece_date, item.total_incl_vat_cents),
        url: v2(RECETTES_V2, fy, record: item.id) }
    when Transaction
      { libelle: item.counterpart.presence || item.memo.presence || I18n.t("administratio.tva.untitled"), detail: detail(item.date, item.amount_cents),
        url: v2(MOUVEMENTS_V2, fy, record: item.id) }
    when FiscalYear
      { libelle: t("year_title", label: item.label), detail: nil, exercice_id: item.id, url: nil }
    end
  end

  def detail(date, cents) = [ (I18n.l(date) if date), H.eur_cents(cents) ].compact.join(" · ")

  def v2(base, fy, **args)
    "#{base}?#{{ structure_id: fy.structure_id, fiscal_year: fy.starts_on.year }.merge(args).to_query}"
  end

  def pieces_ouvertes(fy, block, key, kind)
    block = block.to_h
    items = Array(block["items"])
    {
      titre: I18n.t("administratio.fiscal_years.#{key}", count: block["count"].to_i),
      aide: t("#{key}_hint"),
      total_cents: block["total_cents"].to_i,
      elements: items.map do |i|
        year = i["date"].present? ? Date.parse(i["date"]).year : fy.starts_on.year
        { id: i["id"], reference: i["reference"], libelle: i["name"].presence || I18n.t("administratio.tva.untitled"), tiers: i["party"].presence,
          total_cents: i["total_cents"].to_i,
          url: "#{kind == 'expense' ? DEPENSES_V2 : RECETTES_V2}?#{{ structure_id: fy.structure_id, fiscal_year: year, record: i['id'] }.to_query}" }
      end,
      plus: block["count"].to_i > items.size ? t("more", count: block["count"].to_i - items.size) : nil
    }
  end

  # L'état des recettes et dépenses au modèle légal, l'exercice précédent en
  # regard, et l'état du patrimoine ; le PDF (rendu par Rails, nouvel onglet).
  def comptes_annuels(fy, legal, previous)
    before = previous&.legal
    states = [ [ "expenses", Expense::LEGAL_RUBRICS ], [ "revenues", Revenue::LEGAL_RUBRICS ] ].map do |kind, sections|
      {
        cle: kind,
        libelle: t("pdf.#{kind}"),
        lignes: sections.map do |r|
          { libelle: t("pdf.rubrics.#{r}"), cents: legal.dig(kind, r).to_i, precedent_cents: before && before.dig(kind, r).to_i }
        end,
        total: { libelle: t("pdf.total_#{kind}"), cents: legal[kind].to_h.values.sum, precedent_cents: before && before[kind].to_h.values.sum }
      }
    end
    {
      aide: t("legal_hint"),
      colonnes: { exercice: fy.label, precedent: before && previous.label },
      etats: states,
      rubriques_aide: t("revenue_rubrics_hint"),
      patrimoine: [ [ "avoirs", FiscalYearReport::AVOIRS ], [ "dettes", FiscalYearReport::DETTES ] ].map do |side, keys|
        values = legal.dig("patrimoine", side) || {}
        {
          cle: side,
          libelle: "#{t("pdf.#{side}")} au #{I18n.l(fy.ends_on)}",
          total_cents: values.values.sum(&:to_i),
          lignes: keys.reject { |k| values[k].to_i.zero? }.map { |k| { libelle: t("pdf.patrimoine_items.#{k}"), cents: values[k].to_i } }
        }
      end,
      pdf: { libelle: fy.closed? ? t("download_pdf") : t("download_draft"), url: CHEMINS.comptes_administratio_fiscal_year_path(fy) }
    }
  end

  # L'annexe telle que le formulaire la saisit : les postes du patrimoine
  # (calculés, ou saisis en euros), puis les trois textes.
  def annexe(fy, legal)
    manual = fy.annex_patrimoine
    subsidies = fy.open? ? Subsidy.annex_lines(fy.structure, fy.ends_on) : []
    rights = fy.annex.to_h["droits_engagements"].presence
    {
      titre: t("annex_title", label: fy.label),
      figee: fy.closed?,
      montant_au: t("annex_amount_hint", date: I18n.l(fy.ends_on, format: :long)),
      patrimoine: [ [ "avoirs", FiscalYearReport::AVOIRS ], [ "dettes", FiscalYearReport::DETTES ] ].map do |side, keys|
        {
          cle: side,
          libelle: t("pdf.#{side}"),
          postes: keys.map do |k|
            computed = FiscalYearReport::COMPUTED.include?(k)
            { cle: k, libelle: t("pdf.patrimoine_items.#{k}"), calcule: computed,
              cents: computed ? legal.dig("patrimoine", side, k).to_i : manual[k].to_i }
          end
        }
      end,
      textes: [
        { cle: "regles_evaluation", libelle: t("annex.fields.regles_evaluation"), valeur: fy.regles_evaluation, aide: nil },
        { cle: "droits_engagements", libelle: t("annex.fields.droits_engagements"), valeur: rights || subsidies.join("\n").presence,
          aide: [ t("annex.fields.droits_engagements_hint"), (t("annex.fields.droits_engagements_subsidies") if rights.nil? && subsidies.any?) ].compact.join(" ") },
        { cle: "informations", libelle: t("annex.fields.informations"), valeur: fy.annex.to_h["informations"], aide: nil }
      ]
    }
  end

  # L'approbation par l'AG (six mois), la décharge, le dépôt au greffe (trente jours).
  def approbation(fy)
    step = fy.approval_stage
    assemblies = hub.general_assemblies.where(structure: fy.structure).where("held_on > ?", fy.ends_on).order(:held_on)
    {
      etape: step.to_s,
      en_retard: fy.approval_late?,
      texte: t("approval_stage.#{step}",
               due: I18n.l(fy.approval_due_on, format: :long),
               filing_due: (I18n.l(fy.filing_due_on, format: :long) if fy.filing_due_on),
               assembly: (I18n.l(fy.approved_by_assembly.held_on, format: :long) if fy.approved_by_assembly),
               filed: (I18n.l(fy.filed_on, format: :long) if fy.filed_on)),
      decharge: fy.approved? ? (fy.discharge_granted? ? t("discharge_granted") : t("discharge_missing")) : nil,
      aide: t("approval_hint"),
      assemblee_id: fy.approved_by_assembly_id,
      decharge_accordee: fy.discharge_granted?,
      depose_le: fy.filed_on&.iso8601,
      assemblees: assemblies.map do |a|
        { cle: a.id.to_s, libelle: a.display_title || I18n.t("administratio.governance.assembly_of", date: I18n.l(a.held_on)) }
      end,
      nouvelle_assemblee: Administratio::LiensReact.assemblee_neuve(structure_id: fy.structure_id)
    }
  end
end
