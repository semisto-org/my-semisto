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
  def self.cents(texte)
    t = texte.to_s.gsub(/[\s  €]/, "")
    t = t.delete(".").tr(",", ".") if t.include?(",")
    return nil unless t.match?(/\A-?\d+(\.\d+)?\z/)
    (BigDecimal(t) * 100).round.to_i
  end

  def as_json(*)
    lignes = filtre.recent.includes(:poles, :lines, :supplier_contact, allocations: :project)
                   .with_attached_documents.limit(plafond).to_a
    rapprochees = Transaction.where(reconciled_document_type: "Expense", reconciled_document_id: lignes.map(&:id))
                             .group(:reconciled_document_id).count
    total = filtre.count
    {
      filtres: filtres_json,
      onglets: onglets,
      colonnes: colonnes_json,
      lignes: lignes.map { |e| ligne(e, rapprochees[e.id].to_i) },
      total: total,
      plafond: plafond,
      tronque: total > plafond,
      totaux: { amount_excl_vat: filtre.sum(:amount_excl_vat_cents), total_incl_vat: filtre.sum(:total_incl_vat_cents) },
      aucune: !hub.expenses.exists?,
      peppol_a_traiter: hub.billit_invoices.cost.pending.count,
      liens: { nouvelle: CHEMINS.new_administratio_expense_path, peppol: CHEMINS.administratio_peppol_invoices_path }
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
      montant_min: min,
      montant_max: max,
      justificatif: justificatif_manquant? ? "manquant" : nil,
      sans_justificatif: base_sans_bascule.sans_justificatif.count,
      actifs: [ requete, trimestre, pole, sans_pole? || nil, projet, min, max, justificatif_manquant? || nil ].any?,
      options: {
        trimestres: trimestres.map { |q| { cle: q.key, libelle: q.label } },
        poles: poles.map { |p| { cle: p.id.to_s, libelle: p.label } } + [ { cle: "aucun", libelle: I18n.t("administratio.liste.sans_pole") } ],
        projets: projets.map { |p| { cle: p.id.to_s, libelle: p.name } }
      }
    }
  end

  # ── Une rangée ───────────────────────────────────────────────────────────

  def ligne(e, rapprochements)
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
      total_incl_vat: e.total_incl_vat_cents.to_i
    }
  end

  def justificatif(e)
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
