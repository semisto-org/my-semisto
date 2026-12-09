# v2 : la liste des DÉPENSES d'Administratif en React
# (`/app/administratif/depenses`), telle que l'écran v1
# `Administratio::ExpensesController#index` la compose : les mêmes filtres
# (statut, recherche, trimestre de l'exercice, pôle ou « sans pôle », projet
# ventilé, montant, « sans justificatif », structure), les mêmes comptes par
# onglet, les mêmes totaux sur tout le filtre, et les colonnes choisies par la
# personne (`Administratio::TableColumns`). Lecture pure.
#
# Plus de pagination, comme en v1, mais un plafond : au-delà de PLAFOND lignes,
# la liste s'arrête et le dit (les totaux, eux, portent sur tout le filtre).
class Administratio::DepensesVue
  PLAFOND = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :plafond, default: PLAFOND
  ONGLETS = %w[ready_for_payment processing planned paid].freeze
  TABLE = "expenses".freeze

  attr_reader :hub, :user, :structure, :annee, :params

  def initialize(hub:, user:, structure:, annee:, params:)
    @hub, @user, @structure, @annee, @params = hub, user, structure, annee, params
  end

  # Un montant saisi en euros (« 1 234,56 », « 12.345,67 », « 99.5 ») en cents,
  # nil s'il ne se lit pas. Une virgule présente est la décimale : les points
  # sont alors des séparateurs de milliers.
  def self.cents(texte) = MontantSaisi.cents(texte)

  def as_json(*)
    lignes = filtre.recent.includes(:poles, :lines, :supplier_contact, allocations: :project)
                   .with_attached_documents.limit(plafond).to_a
    rapprochees = self.class.rapprochements(lignes)
    clotures = self.class.clotures(hub)
    total = filtre.count
    {
      filtres: filtres_json,
      onglets: onglets,
      colonnes: colonnes_json,
      lignes: lignes.map { |e| self.class.ligne(e, *rapprochees.fetch(e.id, [ 0, [] ]), clotures) },
      total: total,
      plafond: plafond,
      tronque: total > plafond,
      totaux: { amount_excl_vat: filtre.sum(:amount_excl_vat_cents), total_incl_vat: filtre.sum(:total_incl_vat_cents) },
      aucune: !hub.expenses.exists?,
      peppol_a_traiter: hub.billit_invoices.cost.pending.count,
      liens: { nouvelle: CHEMINS.new_administratio_expense_path, peppol: "/app/administratif/peppol" }
    }
  end

  # La préférence de colonnes, telle que le menu la montre.
  def self.colonnes_json(colonnes, table)
    {
      table: table,
      ordre: colonnes.all,
      masquees: colonnes.hidden,
      requises: colonnes.required,
      defaut: colonnes.default?,
      libelles: colonnes.all.index_with do |c|
        commun = I18n.t("administratio.liste.colonnes.noms.#{c}", default: c.humanize)
        I18n.t("administratio.liste.colonnes.tables.#{table}.#{c}", default: commun)
      end
    }
  end

  private

  def colonnes_json = self.class.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE)

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def statut = Expense::STATUSES.include?(params[:status]) ? params[:status] : nil
  def requete = params[:q].to_s.strip.presence
  def exercice_periode = @exercice_periode ||= Administratio::AccueilVue.new(hub: hub, user: user, structure: structure, annee: annee).exercice_periode
  def trimestres = @trimestres ||= VatReturn.quarters_for(hub).select { |q| exercice_periode.nil? || exercice_periode.cover?(q.range.first) }
  def trimestre = @trimestre ||= trimestres.detect { |q| q == VatReturn::Quarter.from_key(params[:quarter]) }
  def poles = @poles ||= hub.poles.where(enabled: true).order(:position).to_a
  def pole = @pole ||= poles.find { |p| p.id.to_s == params[:pole_id].to_s }
  def sans_pole? = params[:pole_id] == "aucun"
  def justificatif_manquant? = params[:justificatif] == "manquant"

  def projets
    @projets ||= begin
      ids = ExpenseAllocation.where(expense_id: hub.expenses.select(:id)).distinct.select(:project_id)
      hub.projects.where(id: ids).order(:name).to_a
    end
  end

  def projet = @projet ||= projets.find { |p| p.id.to_s == params[:project_id].to_s }

  def bornes
    @bornes ||= begin
      min, max = self.class.cents(params[:montant_min]), self.class.cents(params[:montant_max])
      min, max = max, min if min && max && min > max
      [ min, max ]
    end
  end

  # Tout sauf le statut et la bascule : les onglets et la bascule comptent dedans.
  def base_sans_bascule
    @base_sans_bascule ||= begin
      s = hub.expenses.search(requete).for_period(exercice_periode).for_period(trimestre&.range)
      s = s.where(structure_id: structure.id) if structure
      s = s.where(id: ExpensePole.where(pole_id: pole.id).select(:expense_id)) if pole
      s = s.where.missing(:expense_poles) if sans_pole?
      min, max = bornes
      s = s.where(total_incl_vat_cents: min..max) if min || max
      s = s.where(id: ExpenseAllocation.where(project_id: projet.id).select(:expense_id)) if projet
      s
    end
  end

  def base = @base ||= justificatif_manquant? ? base_sans_bascule.sans_justificatif : base_sans_bascule
  def filtre = @filtre ||= base.with_status(statut)

  def onglets
    comptes = base.group(:status).count
    [ { cle: nil, libelle: I18n.t("administratio.liste.tous"), nombre: comptes.values.sum } ] +
      ONGLETS.map { |s| { cle: s, libelle: I18n.t("administratio.expenses.onglets.#{s}"), nombre: comptes[s].to_i } }
  end

  def filtres_json
    min, max = bornes
    {
      status: statut,
      q: requete,
      quarter: trimestre&.key,
      pole_id: sans_pole? ? "aucun" : pole&.id&.to_s,
      project_id: projet&.id&.to_s,
      projet: projet && { cle: projet.id.to_s, libelle: projet.name },
      montant_min: min,
      montant_max: max,
      justificatif: justificatif_manquant? ? "manquant" : nil,
      sans_justificatif: base_sans_bascule.sans_justificatif.count,
      actifs: [ requete, trimestre, pole, sans_pole? || nil, projet, min, max, justificatif_manquant? || nil ].any?,
      options: {
        trimestres: trimestres.map { |q| { cle: q.key, libelle: q.label } },
        poles: poles.map { |p| { cle: p.id.to_s, libelle: p.label } } + [ { cle: "aucun", libelle: I18n.t("administratio.liste.sans_pole") } ],
        # Le filtre « Projet ventilé » se cherche (`/my/administratif/projets?ventiles=…`) :
        # l'écran ne reçoit que s'il a lieu d'être et le projet retenu.
        projets_ventiles: projets.any?
      }
    }
  end

  # ── Une rangée ───────────────────────────────────────────────────────────

  # La rangée d'UNE pièce, telle que l'édition en ligne la rend.
  def self.ligne_seule(e) = ligne(e, *rapprochements([ e ]).fetch(e.id, [ 0, [] ]))

  # Les exercices clôturés du hub, lus une fois pour toute la liste (la règle de
  # `FiscalYearGuarded#closed_fiscal_year`, sans une requête par rangée).
  def self.clotures(hub) = FiscalYear.closed.where(structure_id: hub.structures.select(:id)).to_a

  # Le verrou d'une pièce d'un exercice clôturé : l'exercice (« 2025 ») et les
  # champs qui y restent libres (v1 `_cellule_editable` : l'infobulle « Exercice X
  # clôturé » et `FISCAL_FREE_ATTRIBUTES`). nil : la pièce n'est pas figée.
  def self.cloture(piece, clotures = nil)
    date = piece.fiscal_date
    annee = if clotures.nil? then piece.closed_fiscal_year
    elsif date then clotures.find { |y| y.structure_id == piece.fiscal_structure_id && y.range.cover?(date) }
    end
    annee && { exercice: annee.label, libres: piece.class::FISCAL_FREE_ATTRIBUTES }
  end

  # Par pièce (dépenses ou recettes) : [nombre de mouvements rapprochés, comptes
  # de ces mouvements] (v1 `reconciled_counts_for` / `reconciled_accounts_for`).
  def self.rapprochements(pieces)
    return {} if pieces.empty?
    mouvements = Transaction.where(reconciled_document_type: pieces.first.class.polymorphic_name, reconciled_document_id: pieces.map(&:id))
                            .pluck(:reconciled_document_id, :cash_account_id)
    comptes = CashAccount.where(id: mouvements.map(&:last).uniq).index_by(&:id)
    mouvements.group_by(&:first).transform_values do |paires|
      [ paires.size, paires.map(&:last).uniq.filter_map { |id| comptes[id] }.sort_by(&:id) ]
    end
  end

  # Le logo d'un compte de trésorerie (v1 `compte_logo`) : une clé connue
  # (stripe, triodos, caisse…) que l'écran dessine, sinon des lettres sur un fond.
  def self.compte(c)
    cle = H.compte_logo_cle(c)
    logo = AdministratioHelper::COMPTE_LOGOS[cle] || {}
    lettres = logo[:lettres] || (cle ? nil : c.name.to_s.scan(/[[:alnum:]]+/).first(2).map { |m| m[0] }.join.upcase.presence || "?")
    { id: c.id, nom: c.name.to_s, logo: cle || "initiales", fond: logo[:fond], lettres: lettres }
  end

  def self.ligne(e, rapprochements, comptes, clotures = nil)
    qui = e.supplier.presence || e.supplier_contact&.display_name
    {
      id: e.id,
      date: e.invoice_date&.iso8601,
      number: e.numbered? ? e.piece_reference : nil,
      allocation: e.allocations.any?,
      supplier: qui && {
        nom: qui,
        url: e.supplier_contact ? CHEMINS.administratio_fournisseur_path(e.supplier_contact) : CHEMINS.par_nom_administratio_fournisseurs_path(nom: qui.squish)
      },
      especes: e.cash?,
      name: e.name.presence,
      category: e.category.presence,
      poles: e.poles.sort_by(&:position).map { |p| { id: p.id, nom: p.label, couleur: H.pole_color_of(p) } },
      project: e.allocations.filter_map { |a| a.project&.name },
      amount_excl_vat: e.amount_excl_vat_cents.to_i,
      vat_rate: H.vat_rate_cell(e),
      multi_taux: e.multi_rate?,
      status: { cle: e.status, libelle: H.expense_status_badge(e.status).last },
      payment_date: e.payment_date&.iso8601,
      payment_type: I18n.t("administratio.expenses.payment_label.#{e.payment_type}", default: e.payment_type.to_s),
      piece: justificatif(e),
      rapprochements: rapprochements,
      comptes: comptes.map { |c| compte(c) },
      total_incl_vat: e.total_incl_vat_cents.to_i,
      cloture: cloture(e, clotures),
      # Les valeurs brutes que les cellules éditables rouvrent.
      valeurs: {
        name: e.name.to_s,
        category: e.category.to_s,
        invoice_date: e.invoice_date&.iso8601,
        payment_date: e.payment_date&.iso8601,
        supplier_contact_id: e.supplier_contact_id&.to_s,
        pole_ids: e.poles.map { |p| p.id.to_s },
        project_id: e.allocations.size == 1 ? e.allocations.first.project_id.to_s : nil,
        plusieurs_projets: e.allocations.size > 1,
        amount_excl_vat: saisie(e.amount_excl_vat_cents),
        total_incl_vat: saisie(e.total_incl_vat_cents),
        vat_rate: e.vat_rate.to_s,
        status: e.status.to_s,
        payment_type: e.payment_type.to_s
      }
    }
  end

  def self.saisie(cents) = cents.nil? ? "" : format("%.2f", cents / 100.0).tr(".", ",")

  def self.justificatif(e)
    docs = e.documents.attachments
    if docs.any?
      { etat: "present", nombre: docs.size, url: CHEMINS.rails_blob_path(docs.first, disposition: "inline", only_path: true) }
    elsif e.justificatif_requis?
      { etat: "manquant", nombre: 0, url: nil }
    elsif e.try(:origine_interne).present?
      { etat: "interne", nombre: 0, url: nil, titre: I18n.t("administratio.liste.justificatif.interne_titre.#{e.origine_interne}") }
    else
      { etat: "attendu", nombre: 0, url: nil }
    end
  end

  CHEMINS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
end
