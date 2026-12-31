# 2026-10-21 (Michael) — Administratif › Fournisseurs : le répertoire des
# contreparties (index) et la page d'UN fournisseur, ses dépenses, ses recettes
# et ses chiffres (show). Toute la logique est dans `AdministratioSupplier`.
#
# Deux adresses pour la page, parce que la donnée est double : `/suppliers/:id`
# pour un contact, `/suppliers/by-name?nom=…` pour un fournisseur qui n'existe
# que comme nom tapé sur des dépenses. Un nom qui désigne un seul contact du hub
# renvoie vers la page de ce contact : une seule page par fournisseur.
#
# 2026-11-01 (Michael) — le répertoire devient un tableau « façon Airtable »
# (colonnes choisies par personne, sans pagination, totaux en pied) ; une ligne
# s'ouvre dans le panneau latéral (`show` / `by_name` dans la frame), et la fiche
# de facturation d'un contact (n° de TVA, e-mail, adresse) s'y modifie
# (`edit` / `update`, Administratio::DrawerEditing) ou depuis sa cellule (`field`).
class Administratio::SuppliersController < Administratio::BaseController
  include Administratio::DrawerEditing

  # La fiche de facturation, la même que celle du client d'une facture.
  CONTACT_FIELDS = Administratio::InvoiceBuyersController::FIELDS
  INLINE_FIELDS = %w[vat_number email].freeze
  DRAWER_RECORDS = 8

  before_action :set_contact, only: %i[edit update field]

  # Le répertoire est l'écran React (`/app/administration/suppliers`, API `my/administration/suppliers`) :
  # mêmes filtres (recherche, rôles, tri), mêmes totaux en pied, mêmes colonnes. La structure, l'exercice
  # (« toutes les années » devient `fiscal_year=tous`), le tri et le contact ouvert (`record`) sont ceux que la
  # garde retient : une structure ou un contact d'un autre hub ne s'emporte pas. Les rôles, eux, s'emportent
  # depuis la requête (la table les croise avec `AdministratioSupplier::ROLES`).
  def index
    set_structure_filter
    @query = params[:q].presence
    @year = chosen_year
    @years = hub_years
    # 2026-11-01 — filtre multi-rôles (`roles[]`) et tri par colonne (`sort_order`, `direction`).
    @roles = Array(params[:roles]).map { |role| LegacyPathRedirect.current_value("roles", role.to_s) } & AdministratioSupplier::ROLES
    @sort_order = LegacyPathRedirect.current_value("sort", params[:tri]).presence_in(AdministratioSupplier::SORTS.keys)
    @direction = @sort_order && params[:direction] == "asc" ? "asc" : "desc"
    redirects_to_react(structure_id: @filter_structure&.id, fiscal_year: (@year || Administratio::FiscalYearScope::ALL), sort: @sort_order, direction: (@direction if @sort_order),
                        record: current_hub.contacts.find_by(id: params[:piece])&.id)
  end

  # La page d'un fournisseur est le tiroir de l'écran React (ventilation par période, pôle et
  # catégorie, mouvements à rapprocher, toutes les pièces) ; le panneau (Turbo Frame) des listes
  # v1 reste servi. Le contact est celui que le HUB connaît (404 sinon), avant toute redirection.
  def show
    contact = current_hub.contacts.find(params[:id])
    return drawer(contact: contact) if drawer_request?
    return if redirects_to_react_supplier(id: contact.id)
    load_data(contact: contact)
  end

  def by_name
    name = params[:nom].to_s.squish
    return redirect_to(administratio_suppliers_path) if name.blank?
    if (contact = AdministratioSupplier.contact_named(current_hub, name))
      return redirect_to administratio_supplier_path(contact, request.query_parameters.except("nom"))
    end
    return drawer(name: name) if drawer_request?
    return if redirects_to_react_supplier(name: name)
    load_data(name: name)
    render :show
  end

  # La fiche de facturation du contact, DANS le panneau.
  def edit
    return redirect_to administratio_supplier_path(@contact) unless drawer_request?
    set_structure_filter
    render :edit, layout: false
  end

  def update
    set_structure_filter
    if @contact.update(params.require(:contact).permit(*CONTACT_FIELDS))
      @year = chosen_year
      @supplier = AdministratioSupplier.new(current_hub, contact: @contact, structure: @filter_structure, year: @year)
      load_drawer
      render_drawer_saved(@contact, "administratio/suppliers/tiroir")
    else
      render :edit, layout: false, status: :unprocessable_content
    end
  end

  # L'édition en ligne d'un champ de la fiche (n° de TVA, e-mail) depuis sa cellule.
  def field
    field = params[:field].to_s
    return head :unprocessable_entity unless INLINE_FIELDS.include?(field)
    set_structure_filter
    ok = @contact.update(field => params[:value].to_s.strip.presence)
    error = ok ? nil : { field: field, message: "#{t("administratio.fournisseurs.colonnes.#{field}")} : #{@contact.errors.messages_for(field.to_sym).to_sentence}", value: params[:value] }
    @contact.reload unless ok
    stream = [ row_stream(@contact, saved: (field if ok), error: error) ]
    stream << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if ok
    render turbo_stream: stream.compact, status: (ok ? :ok : :unprocessable_entity)
  end

  private

  # La structure et l'exercice sont ceux que la garde retient (jamais ceux d'un autre hub) ;
  # « toutes les années » (`year` vide) devient `fiscal_year=tous`.
  def redirects_to_react_supplier(id: nil, name: nil)
    set_structure_filter
    year = chosen_year
    redirects_to_react(id: id, structure_id: @filter_structure&.id, fiscal_year: (year || Administratio::FiscalYearScope::ALL), name: name)
  end

  def set_contact
    @contact = current_hub.contacts.find(params[:id])
  end

  # Le panneau d'un fournisseur : ses chiffres, sa fiche, ses dernières pièces.
  def drawer(contact: nil, name: nil)
    set_structure_filter
    @year = chosen_year
    @supplier = AdministratioSupplier.new(current_hub, contact: contact, name: name, structure: @filter_structure, year: @year)
    load_drawer
    render :tiroir, layout: false
  end

  def load_drawer
    @last = (@supplier.expenses.recent.limit(DRAWER_RECORDS).to_a + @supplier.revenues.recent.limit(DRAWER_RECORDS).to_a)
                   .sort_by { |p| [ p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) ] }
                   .reverse.first(DRAWER_RECORDS)
  end

  # La rangée d'un contact, recalculée sur la période du tableau (structure et
  # année voyagent dans l'adresse de la cellule et du panneau).
  def row_stream(contact, **state)
    year = year_param
    row = AdministratioSupplier.directory(current_hub, structure: @filter_structure, period: year && Date.new(year).all_year)
                                    .find { |l| l.contact&.id == contact.id }
    return nil unless row
    turbo_stream.replace(helpers.dom_id(contact, :rangee), partial: "administratio/suppliers/rangee",
                         locals: { l: row, period: { structure_id: @filter_structure&.id, annee: year || "" }.compact, current: state.delete(:current), **state })
  end

  def drawer_row_stream(contact) = row_stream(contact, current: true)

  def load_data(contact: nil, name: nil)
    set_structure_filter
    @year = chosen_year
    @supplier = AdministratioSupplier.new(current_hub, contact: contact, name: name,
                                                structure: @filter_structure, year: @year)
    @expenses = @supplier.expenses.recent.includes(:poles, :lines, :supplier_contact, allocations: :project)
                            .with_attached_documents.limit(PER_PAGE_RECORDS).to_a
    @revenues = @supplier.revenues.recent.includes(:pole, :contact, :lines, allocations: :project).with_attached_documents
                            .limit(PER_PAGE_RECORDS).to_a
    @expense_counts = reconciled_counts_for(@expenses)
    @expense_accounts = reconciled_accounts_for(@expenses)
    @revenue_counts = reconciled_counts_for(@revenues)
    @revenue_accounts = reconciled_accounts_for(@revenues)
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @picker_projects = proposable_projects # la cellule « Projet » (2026-11-01)
    @expense_category_labels = FinanceCategory.labels_for(current_hub, "expense")
    @revenue_category_labels = FinanceCategory.labels_for(current_hub, "revenue")
  end

  # 2026-10-22 — sans année demandée, celle de l'exercice de la barre ; « Toutes
  # les années » (valeur vide) reste un choix explicite.
  def chosen_year
    return (fiscal_year_period && fiscal_year_year) unless params.key?(:annee)
    year_param.tap { |a| align_fiscal_year_on(a) }
  end

  def year_param
    a = params[:annee].to_i
    a if a.between?(2000, 2100)
  end

  def hub_years
    (current_hub.expenses.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int")) +
     current_hub.revenues.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int")))
      .compact.uniq.sort.reverse
  end
end
