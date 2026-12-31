# v2 : la liste des RECETTES d'Administratif en React
# (`/app/administration/revenues`), telle que l'écran v1
# `Administratio::RevenuesController#index` la compose : les mêmes filtres
# (statut, recherche, trimestre de l'exercice, pôle ou « sans pôle », projet
# ventilé, montant TTC, « sans justificatif », structure), les mêmes comptes par
# onglet, les mêmes totaux sur tout le filtre, et les colonnes choisies par la
# personne (`Administratio::TableColumns`, table « revenues »). Lecture pure.
#
# Le patron est celui des Dépenses (`Administratio::ExpensesView`), dont la
# rangée partage les briques : justificatif (une recette d'origine interne n'en
# attend pas), comptes rapprochés, montants retapés.
class Administratio::RevenuesView
  CAP = Administratio::ExpensesView::CAP
  class_attribute :plafond, default: CAP
  TABS = %w[confirmed draft received].freeze
  TABLE = "revenues".freeze
  D = Administratio::ExpensesView

  attr_reader :hub, :user, :structure, :annee, :params

  def initialize(hub:, user:, structure:, annee:, params:)
    @hub, @user, @structure, @annee, @params = hub, user, structure, annee, params
  end

  def as_json(*)
    rows = filtre.recent.includes(:pole, :contact, :lines, allocations: :project)
                   .with_attached_documents.limit(plafond).to_a
    reconciled = D.rapprochements(rows)
    closings = D.clotures(hub)
    total = filtre.count
    {
      filtres: filters_json,
      onglets: onglets,
      colonnes: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: rows.map { |r| self.class.ligne(r, *reconciled.fetch(r.id, [ 0, [] ]), closings) },
      total: total,
      plafond: plafond,
      tronque: total > plafond,
      totaux: { amount_excl_vat: filtre.sum(:amount_excl_vat_cents), total_incl_vat: filtre.sum(:total_incl_vat_cents) },
      aucune: !hub.revenues.exists?,
      liens: { nouvelle: Administratio::ReactLinks.new_revenue }
    }
  end

  private

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def statut = Revenue::STATUSES.include?(params[:status]) ? params[:status] : nil
  def request_query = params[:q].to_s.strip.presence
  def fiscal_year_period = @fiscal_year_period ||= Administratio::HomeView.new(hub: hub, user: user, structure: structure, annee: annee).fiscal_year_period
  def trimestres = @quarters ||= VatReturn.quarters_for(hub).select { |q| fiscal_year_period.nil? || fiscal_year_period.cover?(q.range.first) }
  def trimestre = @quarter ||= trimestres.detect { |q| q == VatReturn::Quarter.from_key(params[:quarter]) }
  def poles = @poles ||= hub.poles.where(enabled: true).order(:position).to_a
  def pole = @pole ||= poles.find { |p| p.id.to_s == params[:pole_id].to_s }
  def without_pole? = params[:pole_id] == "none"
  def justificatif_manquant? = params[:receipt] == "missing"

  def projets
    @projects ||= begin
      ids = RevenueAllocation.where(revenue_id: hub.revenues.select(:id)).distinct.select(:project_id)
      hub.projects.where(id: ids).order(:name).to_a
    end
  end

  def projet = @projet ||= projets.find { |p| p.id.to_s == params[:project_id].to_s }

  def bounds
    @bounds ||= begin
      min, max = D.cents(params[:amount_min]), D.cents(params[:amount_max])
      min, max = max, min if min && max && min > max
      [ min, max ]
    end
  end

  # Tout sauf le statut et la bascule : les onglets et la bascule comptent dedans.
  # Une recette porte UN pôle (`pole_id`), là où une dépense en porte plusieurs.
  def base_without_toggle
    @base_without_toggle ||= begin
      s = hub.revenues.search(request_query).for_period(fiscal_year_period).for_period(trimestre&.range)
      s = s.where(structure_id: structure.id) if structure
      s = s.where(pole_id: pole.id) if pole
      s = s.where(pole_id: nil) if without_pole?
      min, max = bounds
      s = s.where(total_incl_vat_cents: min..max) if min || max
      s = s.where(id: RevenueAllocation.where(project_id: projet.id).select(:revenue_id)) if projet
      s
    end
  end

  def base = @base ||= justificatif_manquant? ? base_without_toggle.sans_justificatif : base_without_toggle
  def filtre = @filter ||= base.with_status(statut)

  def onglets
    accounts = base.group(:status).count
    [ { cle: nil, libelle: I18n.t("administratio.liste.tous"), nombre: accounts.values.sum } ] +
      TABS.map { |s| { cle: s, libelle: I18n.t("administratio.revenues.onglets.#{s}"), nombre: accounts[s].to_i } }
  end

  def filters_json
    min, max = bounds
    {
      status: statut,
      q: request_query,
      quarter: trimestre&.key,
      pole_id: without_pole? ? "none" : pole&.id&.to_s,
      project_id: projet&.id&.to_s,
      projet: projet && { cle: projet.id.to_s, libelle: projet.name },
      montant_min: min,
      montant_max: max,
      justificatif: justificatif_manquant? ? "missing" : nil,
      sans_justificatif: base_without_toggle.sans_justificatif.count,
      actifs: [ request_query, trimestre, pole, without_pole? || nil, projet, min, max, justificatif_manquant? || nil ].any?,
      options: {
        trimestres: trimestres.map { |q| { cle: q.key, libelle: q.label } },
        poles: poles.map { |p| { cle: p.id.to_s, libelle: p.label } } + [ { cle: "none", libelle: I18n.t("administratio.liste.sans_pole") } ],
        # Le filtre « Projet ventilé » se cherche (`/my/administration/projects?allocated=…`) :
        # l'écran ne reçoit que s'il a lieu d'être et le projet retenu.
        projets_ventiles: projets.any?
      }
    }
  end

  public

  # ── Une rangée ───────────────────────────────────────────────────────────

  # La rangée d'UNE recette, telle que l'édition en ligne la rend.
  def self.single_row(r) = ligne(r, *D.rapprochements([ r ]).fetch(r.id, [ 0, [] ]))

  # Le client : le contact lié, dont la fiche (v1 « fournisseur ») s'ouvre.
  def self.client(r) = r.contact && { nom: r.contact.display_name.to_s, url: Administratio::ReactLinks.fournisseur(contact_id: r.contact.id) }

  def self.pole(r) = r.pole && { id: r.pole.id, nom: r.pole.label, couleur: H.pole_color_of(r.pole) }

  def self.ligne(r, reconciliations, accounts, closings = nil)
    {
      id: r.id,
      date: r.date&.iso8601,
      number: r.numbered? ? r.piece_reference : nil,
      allocation: r.allocations.any?,
      pole: pole(r),
      amount_excl_vat: r.amount_excl_vat_cents.to_i,
      category: r.category.presence,
      name: r.name.presence,
      client: client(r),
      especes: r.cash?,
      project: r.allocations.filter_map { |a| a.project&.name },
      vat_rate: H.vat_rate_cell(r),
      multi_taux: r.multi_rate?,
      status: { cle: r.status, libelle: H.revenue_status_badge(r.status).last },
      received_at: r.received_at&.iso8601,
      payment_method: I18n.t("administratio.revenues.payment_label.#{r.payment_method}", default: r.payment_method.to_s),
      piece: D.justificatif(r),
      rapprochements: reconciliations,
      comptes: accounts.map { |c| D.compte(c) },
      total_incl_vat: r.total_incl_vat_cents.to_i,
      cloture: D.cloture(r, closings),
      # #388 — la part reversée au fonctionnement, sous le TTC.
      contribution: r.contribution_cents.to_i.positive? ? r.contribution_cents.to_i : nil,
      # Les valeurs brutes que les cellules éditables rouvrent.
      valeurs: {
        name: r.name.to_s,
        category: r.category.to_s,
        date: r.date&.iso8601,
        received_at: r.received_at&.iso8601,
        contact_id: r.contact_id&.to_s,
        pole_id: r.pole_id&.to_s,
        project_id: r.allocations.size == 1 ? r.allocations.first.project_id.to_s : nil,
        plusieurs_projets: r.allocations.size > 1,
        amount_excl_vat: D.saisie(r.amount_excl_vat_cents),
        total_incl_vat: D.saisie(r.total_incl_vat_cents),
        vat_rate: r.vat_rate.to_s,
        status: r.status.to_s,
        payment_method: r.payment_method.to_s
      }
    }
  end

  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
end
