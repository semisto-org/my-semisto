# Administratio — la DÉCLARATION TVA d'un trimestre (grilles belges). PORO de
# lecture pure : agrège les dépenses/recettes du hub sur le trimestre et les ventile
# dans les grilles de la déclaration périodique, comme la feuille de calcul
# historique de Michael. Fournit aussi la ventilation par taux et les contrôles de
# complétude. Dates : mêmes bases que l'Overview (COALESCE facture/création).
#
# Audit comptable 2026-10-20 (priorité 5) — les grilles suivent la notice
# d'Intervat (cadres II à IV) :
#   • sorties : 01/02/03 par taux ; 00 les opérations exemptées par l'article 44
#     (des formations l'ont été par le passé ; ce n'est plus le cas) ; 44 les services
#     à un assujetti d'un autre État membre ; les cotisations, dons et subsides
#     sont HORS CHAMP et n'entrent dans aucune grille ;
#   • entrées : 81/82 les achats ; l'autoliquidation va en 86 (biens venus d'un
#     autre État membre) ou 88 (services d'un prestataire européen), TVA en 55,
#     et en 87 (services d'un prestataire hors UE, et travaux immobiliers d'un
#     entrepreneur belge sous le régime du cocontractant — art. 51 § 2), TVA en 56 ;
#   • notes de crédit (pièces négatives) : 49/64 délivrées, 85/63 reçues.
# L'autoliquidation se calcule au taux saisi sur la dépense, jamais estimée : une
# pièce étrangère sans taux reste listée dans les contrôles.
class VatReturn
  Quarter = Struct.new(:year, :number) do
    def range  = Date.new(year, (number - 1) * 3 + 1, 1).all_quarter
    def key    = "#{year}-T#{number}"
    def label  = "T#{number} #{year}"
    def self.from_key(key)
      m = key.to_s.match(/\A(\d{4})-T([1-4])\z/)
      m && new(m[1].to_i, m[2].to_i)
    end
    def self.of(date) = new(date.year, (date.month - 1) / 3 + 1)
    # Déclarant trimestriel : déclaration et paiement le 25 du mois qui suit le
    # trimestre (depuis 2025 ; le 20 reste la règle des déclarants mensuels).
    def due_on = (range.end + 1).change(day: 25)
  end

  attr_reader :hub, :quarter, :structure

  # La déclaration est PAR STRUCTURE (2026-07-23) : chaque structure a son régime
  # TVA ; sans structure explicite, la structure par défaut du hub.
  def initialize(hub, quarter, structure: nil)
    @hub = hub
    @quarter = quarter
    @structure = structure || Structure.default_for(hub)
  end

  # Franchise de la taxe : pas de déclaration périodique pour cette structure.
  def franchise? = structure&.franchise?

  # Trimestre par défaut = le dernier trimestre RÉVOLU (celui qu'on déclare).
  def self.default_quarter = Quarter.of(Date.current.beginning_of_quarter - 1)

  # Tous les trimestres couverts par les données du hub, du plus récent au plus
  # ancien (bornés par sécurité), pour le sélecteur.
  def self.quarters_for(hub)
    first_date = [
      hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
      hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)"))
    ].compact.min || Date.current
    q = Quarter.of(first_date)
    last = Quarter.of(Date.current.end_of_quarter)
    list = []
    while ([ q.year, q.number ] <=> [ last.year, last.number ]) <= 0 && list.size < 60
      list << q
      q = q.number == 4 ? Quarter.new(q.year + 1, 1) : Quarter.new(q.year, q.number + 1)
    end
    list.reverse
  end

  def range = quarter.range

  # ── Périmètre : documents datés dans le trimestre. Les recettes brouillon et les
  # dépenses planifiées sont EXCLUES des grilles mais remontées dans les contrôles.
  def expenses = @expenses ||= scoped(hub.expenses).for_period(range).where.not(status: "planned").includes(:lines).to_a
  def revenues = @revenues ||= scoped(hub.revenues).for_period(range).where.not(status: "draft").includes(:lines).to_a

  # Recettes hors champ de la TVA : cotisations, dons et legs, subsides.
  OUT_OF_SCOPE_RUBRICS = %w[cotisations dons_legs subsides].freeze
  # Grilles du cadre II portées par les taux du hub.
  RATE_GRIDS = { "6" => "01", "12" => "02", "21" => "03" }.freeze
  # Ordre de la déclaration (et de l'export Intervat).
  GRIDS = %w[00 01 02 03 44 49 54 55 56 59 61 62 63 64 81 82 85 86 87 88].freeze

  # ── Grilles sorties (recettes, bases HT) ────────────────────────────────────
  def grid_00 = output_base("00")
  def grid_01 = output_base("01")
  def grid_02 = output_base("02")
  def grid_03 = output_base("03")
  def grid_44 = output_base("44")
  # Notes de crédit délivrées (recettes négatives), HT.
  def grid_49 = output_slices.select { |sl| %w[00 01 02 03].include?(sl[:grid]) && sl[:ht].negative? }.sum { |sl| -sl[:ht] }
  # Hors champ : n'entre dans aucune grille, montré pour mémoire.
  def out_of_scope_total = output_slices.select { |sl| sl[:grid].nil? }.sum { |sl| sl[:ht] }

  # ── Grilles entrées (dépenses, bases HT) ────────────────────────────────────
  def grid_81 = purchases.select { |e| e.expense_type == "merchandise" }.sum { |e| positive(e.amount_excl_vat_cents) }
  def grid_82 = purchases.reject { |e| e.expense_type == "merchandise" }.sum { |e| positive(e.amount_excl_vat_cents) }
  # Notes de crédit reçues (dépenses négatives), HT.
  def grid_85 = purchases.sum { |e| [ -e.amount_excl_vat_cents.to_i, 0 ].max }
  def grid_86 = reverse_charged(:goods).sum { |e| positive(e.amount_excl_vat_cents) }
  def grid_88 = reverse_charged(:services).sum { |e| positive(e.amount_excl_vat_cents) }
  def grid_87 = reverse_charged(:art_51_2).sum { |e| positive(e.amount_excl_vat_cents) }

  # ── Taxes ───────────────────────────────────────────────────────────────────
  def grid_54 = output_slices.select { |sl| sl[:grid] && sl[:vat].positive? }.sum { |sl| sl[:vat] }
  def grid_64 = output_slices.select { |sl| sl[:grid] && sl[:vat].negative? }.sum { |sl| -sl[:vat] }
  # TVA autoliquidée : sur les acquisitions intracommunautaires (55), sur les
  # services d'un prestataire hors UE et sur les travaux du cocontractant (56).
  def grid_55 = (reverse_charged(:goods) + reverse_charged(:services)).sum { |e| positive(e.eu_vat_cents) }
  def grid_56 = reverse_charged(:art_51_2).sum { |e| positive(e.eu_vat_cents) }
  # TVA déductible : la TVA belge payée sur les achats + la TVA autoliquidée. La
  # TVA étrangère payée à un fournisseur étranger ne se déduit pas en Belgique.
  # Déduction intégrale : Semisto n'est pas un assujetti mixte (Michael,
  # 2026-10-22 : les formations ne sont plus traitées à 0 %).
  def grid_59 = belgian_expenses.sum { |e| positive(e.vat_cents) } + grid_55 + grid_56
  # TVA à reverser sur les notes de crédit reçues.
  def grid_63
    belgian_expenses.sum { |e| [ -e.vat_cents.to_i, 0 ].max } +
      expenses.select { |e| reverse_charged?(e) }.sum { |e| [ -e.eu_vat_cents.to_i, 0 ].max }
  end
  # Régularisations saisies à la main (2026-10-22) : 61 en faveur de l'État, 62
  # en faveur du déclarant — un dépôt passé qui a bougé après coup.
  def adjustments
    @adjustments ||= structure ? hub.vat_adjustments.where(structure: structure).for_quarter(quarter).order(:id).to_a : []
  end
  def grid_61 = adjustments.select { _1.grid == "61" }.sum(&:amount_cents)
  def grid_62 = adjustments.select { _1.grid == "62" }.sum(&:amount_cents)
  # Solde : positif → grille 71 (taxe due à l'État), négatif → grille 72.
  def balance = grid_54 + grid_55 + grid_56 + grid_61 + grid_63 - grid_59 - grid_62 - grid_64
  def grid_71 = [ balance, 0 ].max
  def grid_72 = [ -balance, 0 ].max

  # Les grilles non nulles, dans l'ordre de la déclaration, soldes compris :
  # { "03" => cents, … }. C'est ce qu'on dépose (et qu'on fige au dépôt).
  def grids
    (GRIDS + %w[71 72]).index_with { |g| public_send(:"grid_#{g}") }.reject { |_, v| v.zero? }
  end

  # ── Ventilation par taux (miroir des onglets trimestriels de la feuille) ────
  # → [{ rate:, label:, expenses_ht:, expenses_vat:, revenues_ht:, revenues_vat: }]
  def rate_breakdown
    rates = (hub.vat_rates + Hub::UNIVERSAL_VAT_KEYS + Hub::EXPENSE_ONLY_VAT_KEYS).uniq
    rates.filter_map do |rate|
      ex = expense_slices.select { |sl| sl[:rate] == rate }
      rv = revenue_slices.select { |sl| sl[:rate] == rate }
      next if ex.empty? && rv.empty?
      { rate: rate,
        expenses_ht: ex.sum { |sl| sl[:ht] }, expenses_vat: ex.sum { |sl| sl[:vat] },
        revenues_ht: rv.sum { |sl| sl[:ht] }, revenues_vat: rv.sum { |sl| sl[:vat] } }
    end
  end

  def expenses_ht_total  = expenses.sum(&:amount_excl_vat_cents)
  def expenses_ttc_total = expenses.sum(&:total_incl_vat_cents)
  def revenues_ht_total  = revenues.sum(&:amount_excl_vat_cents)
  def revenues_ttc_total = revenues.sum(&:total_incl_vat_cents)

  # ── Contrôles de complétude ─────────────────────────────────────────────────
  # → [{ key:, items: }] — chaque contrôle vide est omis. La déclaration n'est
  # « prête » que si tous les contrôles sont vides.
  def completeness_checks
    @completeness_checks ||= [
      { key: :draft_revenues,     items: scoped(hub.revenues).for_period(range).where(status: "draft").to_a },
      { key: :planned_expenses,   items: scoped(hub.expenses).for_period(range).where(status: "planned").to_a },
      { key: :undated_expenses,   items: expenses.select { |e| e.invoice_date.nil? } },
      { key: :undated_revenues,   items: revenues.select { |r| r.date.nil? } },
      { key: :missing_documents,  items: expenses.reject { |e| e.documents.attached? } }, # #389 — zéro pièce
      # Une pièce étrangère sans taux d'autoliquidation reste à vérifier : « 0 % »
      # dit qu'il n'y a rien à autoliquider (hôtel à l'étranger…).
      { key: :reverse_charge_to_verify, items: foreign_expenses.select { |e| e.eu_vat_rate.blank? } },
      { key: :unreconciled_transactions, items: hub.transactions.to_reconcile.where(date: range).to_a }
    ].select { |c| c[:items].any? }
  end

  def ready? = completeness_checks.empty?

  # ── Les pièces du trimestre, à corriger depuis la page TVA (2026-10-21) ────
  # TOUTES les pièces datées dans le trimestre, brouillons et planifiées compris :
  # c'est d'ici qu'on les corrige. Les recettes du shop (ventes du comptoir ou du
  # webshop) ont leur onglet.
  SHOP_CATEGORIES = [ "shop", Shop::Sale::REVENUE_CATEGORY.downcase ].freeze

  def records_expenses
    @records_expenses ||= scoped(hub.expenses).for_period(range)
      .includes(:lines, :poles, :supplier_contact, documents_attachments: :blob)
      .order(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date), expenses.id")).to_a
  end

  def records_revenues = all_period_revenues.reject { |r| shop_revenue?(r) }
  def records_shop     = all_period_revenues.select { |r| shop_revenue?(r) }

  def shop_revenue?(revenue)
    revenue.shop_sale_id.present? || revenue.origine_interne == "comptoir" ||
      SHOP_CATEGORIES.include?(revenue.category.to_s.strip.downcase)
  end

  # Ce qui manque sur UNE pièce, dans la langue des contrôles de complétude :
  # [{ key:, level: :bloque | :a_verifier }]. « bloque » = la pièce figure dans un
  # contrôle qui empêche la déclaration d'être prête ; « à vérifier » = elle passe,
  # mais une information attendue manque (n° TVA d'un fournisseur européen…).
  def record_issues(record)
    record.is_a?(Expense) ? expense_issues(record) : revenue_issues(record)
  end

  def record_issue?(record) = record_issues(record).any?

  def all_period_revenues
    @all_period_revenues ||= scoped(hub.revenues).for_period(range)
      .includes(:lines, :pole, :contact, :shop_sale, documents_attachments: :blob)
      .order(Arel.sql("COALESCE(revenues.date, revenues.created_at::date), revenues.id")).to_a
  end

  # La déclaration déposée pour ce trimestre, s'il y en a une.
  def declaration
    return @declaration if defined?(@declaration)
    @declaration = structure && structure.vat_declarations.find_by(year: quarter.year, quarter: quarter.number)
  end

  private

  def expense_issues(e)
    list = []
    list << { key: :planned, level: :bloque } if e.status == "planned"
    list << { key: :undated, level: :bloque } if e.invoice_date.nil?
    list << { key: :missing_document, level: :bloque } if e.status != "planned" && !e.documents.attached?
    if e.billing_zone != "belgium"
      list << { key: :reverse_charge, level: :bloque } if e.eu_vat_rate.blank?
      list << { key: :supplier_vat_number, level: :a_verifier } if e.billing_zone == "intra_eu" && contact_vat_number(e.supplier_contact).blank?
    end
    list
  end

  def revenue_issues(r)
    list = []
    list << { key: :draft, level: :bloque } if r.status == "draft"
    list << { key: :undated, level: :bloque } if r.date.nil?
    rates = r.multi_rate? ? r.lines.map(&:vat_rate) : [ r.vat_rate ]
    list << { key: :client_vat_number, level: :a_verifier } if rates.include?("intracom") && contact_vat_number(r.contact).blank?
    # 0 % hors cotisations/dons/subsides : la recette n'entre dans AUCUNE grille.
    if rates.include?("0") && !OUT_OF_SCOPE_RUBRICS.include?(r.legal_rubric)
      list << { key: :zero_rate, level: :a_verifier }
    end
    list
  end

  def contact_vat_number(contact) = contact&.vat_number

  # Périmètre structure : appliqué partout où des pièces entrent dans les calculs.
  def scoped(relationship) = structure ? relationship.where(structure_id: structure.id) : relationship

  def positive(cents) = [ cents.to_i, 0 ].max

  def output_base(grid) = output_slices.select { |sl| sl[:grid] == grid }.sum { |sl| positive(sl[:ht]) }

  # Achats des grilles 81-83 : ni salaires ni impôts.
  def purchases = expenses.reject { |e| %w[salaries taxes].include?(e.expense_type) }

  def foreign_expenses = @foreign_expenses ||= expenses.reject { |e| e.billing_zone == "belgium" }
  def belgian_expenses = expenses.select { |e| e.billing_zone == "belgium" }

  # Autoliquidée : pièce dont le taux à autoliquider est saisi (la TVA belge
  # qu'on acquitte soi-même, `eu_vat_cents`). « 0 % » = rien à autoliquider.
  # Une pièce belge autoliquidée relève du cocontractant.
  def reverse_charged?(expense) = expense.eu_vat_cents.to_i.nonzero?

  def reverse_charged(kind)
    @reverse_charged ||= expenses.select { |e| reverse_charged?(e) }.group_by do |e|
      next :art_51_2 if %w[belgium extra_eu].include?(e.billing_zone)
      e.supply_nature == "goods" ? :goods : :services
    end
    @reverse_charged.fetch(kind, [])
  end

  # Chaque tranche de recette (une par ligne d'une recette multi-taux) va dans
  # sa grille : nil = hors champ (cotisations, dons, subsides, ou 0 %).
  def output_slices
    @output_slices ||= revenue_slices.map { |sl| sl.merge(grid: output_grid(sl)) }
  end

  def output_grid(slice)
    return RATE_GRIDS[slice[:rate]] if RATE_GRIDS.key?(slice[:rate])
    return "44" if slice[:rate] == "intracom"
    return nil if OUT_OF_SCOPE_RUBRICS.include?(slice[:rubric])
    "00" if slice[:rate] == "exempt"
  end

  # Une recette mono-taux = une tranche ; une multi-taux = une tranche par ligne.
  # C'est la base commune des grilles sorties et de la ventilation par taux.
  # Même découpage côté dépenses (multi-taux ligne par ligne).
  def expense_slices
    @expense_slices ||= expenses.flat_map do |e|
      if e.multi_rate?
        e.lines.map { |l| { rate: l.vat_rate, ht: l.amount_excl_vat_cents.to_i, vat: l.vat_cents.to_i } }
      else
        [ { rate: e.vat_rate, ht: e.amount_excl_vat_cents.to_i, vat: e.vat_cents.to_i } ]
      end
    end
  end

  def revenue_slices
    @revenue_slices ||= revenues.flat_map do |r|
      if r.multi_rate?
        r.lines.map { |l| { rate: l.vat_rate, ht: l.amount_excl_vat_cents.to_i, vat: l.vat_cents.to_i, rubric: r.legal_rubric } }
      else
        [ { rate: r.vat_rate, ht: r.amount_excl_vat_cents.to_i, vat: r.vat_cents.to_i, rubric: r.legal_rubric } ]
      end
    end
  end
end
