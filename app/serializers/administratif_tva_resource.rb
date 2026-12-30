# v2 : la page « TVA » d'Administratif (A13, le trimestre), pour l'écran React
# `/app/administration/vat`. Tout ce que l'écran v1 `administratio/tva#show` montre
# et calcule, sans rien recalculer ici : chaque montant vient de `VatReturn`, au
# cent, comme la v1 (synthèse, complétude, grilles, ventilation par taux, dont
# la TVA non déductible, dépôt) ; les pièces du trimestre viennent des mêmes
# listes (`pieces_expenses`, `pieces_revenues`, `pieces_shop`) avec leurs manques
# (`piece_issues`) et leur verrou d'exercice (`fiscal_locked?`).
#
# Les montants sont en cents. Les libellés sont ceux de la v1 (i18n), sauf ceux
# qui portaient un tiret cadratin : l'écran v2 écrit les siens.
class AdministratifTvaResource
  ONGLETS = %w[expenses revenues shop].freeze
  LABEL_KEYS = { "expenses" => "depenses", "revenues" => "recettes", "shop" => "shop" }.freeze
  # Ce que l'écran v1 liste au plus sous chaque contrôle de complétude.
  APERCU_CONTROLE = 20

  # `filtres` : { structures:, structure:, exercice:, exercices:, trimestres:, trimestre: }
  def initialize(vat:, filtres:, onglet:, a_corriger:, admin:, colonnes: nil)
    @vat, @filtres, @onglet, @a_corriger, @admin, @colonnes = vat, filtres, onglet, a_corriger, admin, colonnes
  end

  def serialize
    {
      sous_titre: I18n.t("administratio.tva.subtitle"),
      filtres: filtres_json,
      franchise: (franchise_json if @vat.franchise?),
      verrou: verrou_json,
      synthese: synthese_json,
      completude: completude_json,
      grilles: (grilles_json unless @vat.franchise?),
      ventilation: ventilation_json,
      depot: (depot_json unless @vat.franchise?),
      pieces: pieces_json,
      options: options_json,
      gestes: { corriger_pieces: true, deposer: @admin },
      liens: {
        # Tout est en React : les listes du trimestre, le listing annuel des clients et la
        # structure. Le fichier Intervat est un fichier, rendu par Rails (`/api/v1/administratio/vat/intervat`).
        depenses: "/app/administration/expenses?#{{ quarter: quarter.key, fiscal_year: quarter.year, structure_id: structure&.id }.compact.to_query}",
        recettes: "/app/administration/revenues?#{{ quarter: quarter.key, fiscal_year: quarter.year, structure_id: structure&.id }.compact.to_query}",
        listing: Administratio::LiensReact.vers("vat/listing", structure_id: structure&.id, year: quarter.year),
        # Retélécharger reprend la restitution demandée au dépôt ; avant le dépôt,
        # un crédit (solde en faveur du hub) peut la demander, comme la case v1.
        intervat: intervat_url(restitution: @vat.declaration&.restitution_requested?),
        intervat_restitution: (intervat_url(restitution: true) if @vat.declaration.nil? && @vat.balance.negative?),
        structures: "/app/administration/structures"
      }
    }
  end

  # Une pièce telle que sa rangée du tableau la montre (réponse d'une correction).
  def piece(p) = p.is_a?(Expense) ? depense_json(p) : recette_json(p)

  private

  def intervat_url(restitution:)
    "/api/v1/administratio/vat/intervat?#{{ quarter: quarter.key, structure_id: structure&.id, refund: ("1" if restitution) }.compact.to_query}"
  end

  def quarter = @vat.quarter
  def structure = @vat.structure
  def h = ApplicationController.helpers
  def tr(cle, **opts) = I18n.t(cle, **opts)

  def filtres_json
    f = @filtres
    {
      structures: f[:structures].map { |s| { id: s.id, nom: s.name } },
      structure_id: structure&.id,
      exercice: f[:exercice],
      exercices: f[:exercices],
      trimestres: f[:trimestres].map { |q| { cle: q.key, libelle: q.label } },
      trimestre: { cle: quarter.key, libelle: quarter.label, debut: quarter.range.first.iso8601,
                   fin: quarter.range.last.iso8601, echeance: quarter.due_on.iso8601 }
    }
  end

  def franchise_json
    { titre: tr("administratio.tva.franchise_title", structure: structure.name), aide: tr("administratif.tva.franchise_aide") }
  end

  # L'exercice clôturé qui couvre le trimestre : ses pièces ne se corrigent plus.
  def verrou_json
    return nil unless structure
    annee = [ quarter.range.first, quarter.range.last ].filter_map { |d| FiscalYear.closed_covering(structure.id, d) }.first
    return nil unless annee
    message = Expense.new.tap { |e| e.errors.add(:base, :fiscal_year_closed, label: annee.label, structure: structure.name) }.errors.full_messages.first
    { exercice: annee.label, message: message }
  end

  def synthese_json
    solde = @vat.balance
    {
      recettes_ht: @vat.revenues_ht_total, recettes_ttc: @vat.revenues_ttc_total,
      depenses_ht: @vat.expenses_ht_total, depenses_ttc: @vat.expenses_ttc_total,
      resultat_ht: @vat.revenues_ht_total - @vat.expenses_ht_total,
      solde: solde, sens: solde.positive? ? "a_payer" : "a_recuperer",
      solde_libelle: tr(solde.positive? ? "administratio.tva.kpi_balance_due" : "administratio.tva.kpi_balance_credit"),
      verdict: (unless @vat.franchise?
                  montant = h.eur_cents(solde.abs)
                  { texte: tr(solde.positive? ? "administratio.tva.callout_pay" : "administratio.tva.callout_refund", amount: montant, quarter: quarter.label),
                    compte: (tr("administratio.tva.callout_pay_account") if solde.positive?) }
                end)
    }
  end

  def completude_json
    {
      prete: @vat.ready?,
      message: (tr("administratio.tva.ready") if @vat.ready?),
      controles: @vat.completeness_checks.map do |c|
        { cle: c[:key].to_s, libelle: tr("administratio.tva.checks.#{c[:key]}"), nombre: c[:items].size,
          elements: c[:items].first(APERCU_CONTROLE).map { |i| element_controle(i) },
          autres: [ c[:items].size - APERCU_CONTROLE, 0 ].max }
      end
    }
  end

  def element_controle(item)
    case item
    when Expense
      { sorte: "depense", id: item.id, libelle: item.name.presence || tr("administratio.tva.untitled"), montant: item.total_incl_vat_cents,
        url: Administratio::LiensReact.depense_a_modifier(item.id) }
    when Revenue
      { sorte: "recette", id: item.id, libelle: item.name.presence || tr("administratio.tva.untitled"), montant: item.total_incl_vat_cents,
        url: Administratio::LiensReact.recette_a_modifier(item.id) }
    else # Transaction : à rapprocher
      { sorte: "mouvement", id: item.id, libelle: item.counterpart.presence || item.memo.presence || tr("administratio.tva.untitled"),
        date: item.date&.iso8601, compte: item.cash_account&.name, memo: (item.memo if item.memo.present? && item.memo != item.counterpart),
        montant: item.amount_cents, url: Administratio::LiensReact.rapprochement(record: item.id, fiscal_year: quarter.year, structure_id: structure&.id) }
    end
  end

  # Les grilles dans l'ordre et avec les mêmes conditions d'affichage que la v1 :
  # les grilles de notes de crédit et de régularisation n'y sont que non nulles.
  def grilles_json
    grille = ->(code, total: false) { { code: code, libelle: tr("administratio.tva.grids.g#{code}"), montant: @vat.public_send(:"grid_#{code}"), total: total } }
    nonnul = ->(code) { @vat.public_send(:"grid_#{code}").nonzero? }
    sorties = (%w[00 01 02 03 44] + (nonnul.("49") ? %w[49] : [])).map { |c| grille.(c) } +
              (%w[54] + (nonnul.("61") ? %w[61] : []) + (nonnul.("64") ? %w[64] : [])).map { |c| grille.(c, total: true) }
    entrees = (%w[81 82] + (nonnul.("85") ? %w[85] : []) + %w[86 88 87]).map { |c| grille.(c) } +
              (%w[55 56] + (nonnul.("63") ? %w[63] : []) + %w[59] + (nonnul.("62") ? %w[62] : [])).map { |c| grille.(c, total: true) }
    {
      sorties: sorties, entrees: entrees,
      hors_champ: { libelle: tr("administratio.tva.out_of_scope"), montant: @vat.out_of_scope_total },
      soldes: %w[71 72].map { |c| grille.(c, total: true) },
      note: tr("administratio.tva.intracom_note")
    }
  end

  # La ventilation par taux, et sa ligne de total telle que la v1 la calcule
  # (TVA des recettes = grille 54). « TVA non déductible » y a sa ligne : le
  # HTVA porte tout le coût, la TVA est nulle, rien n'entre en grille 59.
  def ventilation_json
    {
      lignes: @vat.rate_breakdown.map do |r|
        { taux: r[:rate], libelle: tr("administratio.tva.rates.#{r[:rate]}", default: "#{r[:rate]} %"),
          depenses_ht: r[:expenses_ht], depenses_tva: r[:expenses_vat], recettes_ht: r[:revenues_ht], recettes_tva: r[:revenues_vat] }
      end,
      total: { depenses_ht: @vat.expenses_ht_total, depenses_tva: @vat.expenses.sum(&:vat_cents),
               recettes_ht: @vat.revenues_ht_total, recettes_tva: @vat.grid_54 },
      vide: (tr("administratio.tva.empty_body") if @vat.rate_breakdown.empty?)
    }
  end

  def depot_json
    declaration = @vat.declaration
    export = VatReturnIntervat.new(@vat)
    {
      echeance: quarter.due_on.iso8601,
      echeance_passee: quarter.due_on < Date.current,
      regularisations: regularisations_json,
      declaration: (if declaration
                      VatDeclarationResource.new(declaration).serializable_hash.merge(
                        "en_retard" => declaration.late?, "a_payer" => declaration.to_pay?, "payee" => declaration.paid?,
                        "ecarts" => declaration.drift(@vat).map { |g, (avant, apres)| { code: g, libelle: tr("administratio.tva.grids.g#{g}"), depose: avant, calcule: apres } }
                      )
                    end),
      intervat: { pret: export.ready?,
                  manques: export.missing.map { |k| tr("administratio.tva.intervat_missing.#{k}", structure: structure&.name) },
                  url: "/api/v1/administratio/vat/intervat?quarter=#{quarter.key}&structure_id=#{structure&.id}" }
    }
  end

  # Les régularisations du trimestre (grilles 61 et 62), comme la v1 les liste
  # sous les grilles ; elles entrent dans le solde et le fichier Intervat. Les
  # ajouter ou les retirer est réservé aux admins du hub (`vat-adjustments`).
  def regularisations_json
    {
      lignes: @vat.adjustments.map do |a|
        { id: a.id, grille: a.grid, libelle: tr("administratio.tva.grids.g#{a.grid}"), montant: a.amount_cents, motif: a.reason }
      end,
      grilles: VatAdjustment::GRIDS.map { |g| { code: g, libelle: tr("administratio.tva.grids.g#{g}") } },
      # Comme les pièces : un trimestre d'un exercice clôturé ne se régularise plus.
      modifiables: @admin && verrou_json.nil?
    }
  end

  def pieces_json
    listes = { "expenses" => @vat.pieces_expenses, "revenues" => @vat.pieces_revenues, "shop" => @vat.pieces_shop }
    lignes = listes.fetch(@onglet)
    lignes = lignes.select { |p| @vat.piece_issue?(p) } if @a_corriger
    {
      onglet: @onglet, a_corriger: @a_corriger, colonnes: @colonnes,
      onglets: listes.map do |cle, liste|
        { cle: cle, libelle: tr("administratio.tva.pieces.onglets.#{LABEL_KEYS.fetch(cle)}"), nombre: liste.size, a_corriger: liste.count { |p| @vat.piece_issue?(p) } }
      end,
      lignes: lignes.map { |p| piece(p) },
      vide: (@a_corriger ? tr("administratio.tva.pieces.vide_a_corriger") : tr("administratio.tva.pieces.vide.#{LABEL_KEYS.fetch(@onglet)}") if lignes.empty?)
    }
  end

  def manques(p)
    @vat.piece_issues(p).map do |i|
      { cle: i[:key].to_s, niveau: i[:level].to_s, libelle: tr("administratio.tva.pieces.manques.#{i[:key]}"),
        aide: tr("administratio.tva.pieces.manques_titre.#{i[:key]}"),
        champs: AdministratioTvaHelper::TVA_CHAMP_DU_MANQUE.fetch(i[:key], []) }
    end
  end

  # Les champs que la cellule laisse corriger : la liste blanche de la v1, moins
  # le taux d'une pièce à plusieurs taux (ses lignes se corrigent dans la fiche).
  # Dans un exercice clôturé, seuls restent ceux que le verrou laisse libres
  # (`FiscalYearGuarded`) : le statut, l'affectation analytique (pôles) et le
  # n° TVA, qui s'écrit sur le contact et non sur la pièce.
  def champs(p, sorte)
    liste = Administratio::TvaPiecesEcriture::CHAMPS.fetch(sorte)
    liste &= p.fiscal_free_attributes + %w[pole_ids vat_number] if p.fiscal_locked?
    liste -= %w[vat_rate] if p.multi_rate?
    liste -= %w[supply_nature] if sorte == "expense" && p.billing_zone == "belgium"
    liste
  end

  def taux(p) = { valeur: p.vat_rate, libelle: h.vat_rate_cell(p), multi: p.multi_rate? }

  def depense_json(e)
    numero = e.supplier_contact&.vat_number
    {
      sorte: "depense", id: e.id, date: e.invoice_date&.iso8601, libelle: e.name.to_s,
      contrepartie: e.supplier.presence || e.supplier_contact&.display_name, numero_tva: numero.presence,
      taux: taux(e), zone: e.billing_zone, zone_libelle: tr("administratio.expenses.zone_label.#{e.billing_zone}"),
      nature: (e.supply_nature if e.billing_zone != "belgium"),
      nature_libelle: (tr("administratio.expenses.supply_nature_label.#{e.supply_nature}") if e.billing_zone != "belgium" && e.supply_nature.present?),
      autoliquidation: e.eu_vat_rate.presence, type: e.expense_type, type_libelle: tr("administratio.expenses.type_label.#{e.expense_type}"),
      categorie: e.category.presence, poles: e.poles.map { |p| { id: p.id, libelle: p.label } },
      statut: e.status, statut_libelle: h.expense_status_badge(e.status).last,
      **justificatif(e),
      ht: e.amount_excl_vat_cents, tva: e.vat_cents, tva_autoliquidee: e.eu_vat_cents.to_i, ttc: e.total_incl_vat_cents,
      numero: (e.piece_reference if e.numbered?),
      manques: manques(e), verrouillee: e.fiscal_locked?, champs: champs(e, "expense"),
      url: Administratio::LiensReact.depense(e.id)
    }
  end

  def recette_json(r)
    {
      sorte: @vat.shop_revenue?(r) ? "shop" : "recette", id: r.id, date: r.date&.iso8601, libelle: r.name.to_s,
      contrepartie: r.contact&.display_name, numero_tva: r.contact&.vat_number.presence,
      taux: taux(r), rubrique: r.legal_rubric,
      rubrique_libelle: tr("administratio.fiscal_years.pdf.rubrics.#{r.legal_rubric}", default: r.legal_rubric.to_s.humanize),
      categorie: r.category.presence, pole: (r.pole && { id: r.pole.id, libelle: r.pole.label }),
      statut: r.status, statut_libelle: h.revenue_status_badge(r.status).last,
      **justificatif(r),
      ht: r.amount_excl_vat_cents, tva: r.vat_cents, ttc: r.total_incl_vat_cents,
      numero: (r.piece_reference if r.numbered?),
      manques: manques(r), verrouillee: r.fiscal_locked?, champs: champs(r, "revenue"),
      url: Administratio::LiensReact.recette(r.id)
    }
  end

  # La cellule « Pièce » de la v1 (`administratio/_cellule_justificatif`) : les
  # justificatifs joints (la forme de la fiche d'A2, le premier s'ouvre), s'il en
  # faut un, et l'origine interne (comptoir, inscription, cotisation) qui fait le
  # badge « Interne » : l'app est elle-même la pièce.
  def justificatif(p)
    origine = p.try(:origine_interne).presence
    {
      documents: p.documents.attachments.map do |a|
        { id: a.id, nom: a.filename.to_s, url: CHEMINS.rails_blob_path(a, disposition: "inline", only_path: true) }
      end,
      justificatif_requis: p.justificatif_requis?,
      origine_interne: origine,
      origine_interne_libelle: (tr("administratio.liste.justificatif.interne_titre.#{origine}") if origine)
    }
  end

  CHEMINS = Rails.application.routes.url_helpers

  # Les choix des cellules, comme les listes de la v1.
  def options_json
    hub = @vat.hub
    option = ->(valeur, libelle) { { valeur: valeur, libelle: libelle } }
    {
      taux_depense: hub.expense_vat_rate_options.map { |r| option.(r, h.vat_rate_label(r)) },
      taux_recette: hub.vat_rate_options.map { |r| option.(r, h.vat_rate_label(r)) },
      zones: Expense::BILLING_ZONES.map { |z| option.(z, tr("administratio.expenses.zone_label.#{z}")) },
      natures: Expense::SUPPLY_NATURES.map { |n| option.(n, tr("administratio.expenses.supply_nature_label.#{n}")) },
      # Hors Belgique, l'autoliquidation vide est un manque ; en Belgique (le
      # cocontractant), elle est simplement « aucune », comme la cellule v1
      # (dont le libellé, `administratio.expenses.none`, est « Aucun »).
      autoliquidation: [ option.("", tr("administratio.tva.pieces.autoliquidation_vide")) ] + hub.vat_rates.map { |r| option.(r, "#{r} %") },
      autoliquidation_belgique: [ option.("", tr("administratif.tva.autoliquidation_aucune")) ] + hub.vat_rates.map { |r| option.(r, "#{r} %") },
      types: Expense::EXPENSE_TYPES.map { |k| option.(k, tr("administratio.expenses.type_label.#{k}")) },
      statuts_depense: Expense::STATUSES.map { |s| option.(s, h.expense_status_badge(s).last) },
      statuts_recette: Revenue::STATUSES.map { |s| option.(s, h.revenue_status_badge(s).last) },
      rubriques: Revenue::LEGAL_RUBRICS.map { |k| option.(k, tr("administratio.fiscal_years.pdf.rubrics.#{k}", default: k.humanize)) },
      poles: hub.poles.where(enabled: true).order(:position).map { |p| { id: p.id, libelle: p.label } },
      categories_depense: FinanceCategory.labels_for(hub, "expense"),
      categories_recette: FinanceCategory.labels_for(hub, "revenue"),
      contacts: h.tva_contacts_proposes(hub)
    }
  end
end
