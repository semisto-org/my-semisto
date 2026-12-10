# 2026-10-21 (Michael) — Administratif › Fournisseurs : le répertoire des
# contreparties (index) et la page d'UN fournisseur, ses dépenses, ses recettes
# et ses chiffres (show). Toute la logique est dans `AdministratioFournisseur`.
#
# Deux adresses pour la page, parce que la donnée est double : `/suppliers/:id`
# pour un contact, `/suppliers/by-name?nom=…` pour un fournisseur qui n'existe
# que comme nom tapé sur des dépenses. Un nom qui désigne un seul contact du hub
# renvoie vers la page de ce contact : une seule page par fournisseur.
#
# 2026-11-01 (Michael) — le répertoire devient un tableau « façon Airtable »
# (colonnes choisies par personne, sans pagination, totaux en pied) ; une ligne
# s'ouvre dans le panneau latéral (`show` / `par_nom` dans la frame), et la fiche
# de facturation d'un contact (n° de TVA, e-mail, adresse) s'y modifie
# (`edit` / `update`, Administratio::DrawerEditing) ou depuis sa cellule (`champ`).
class Administratio::SuppliersController < Administratio::BaseController
  include Administratio::DrawerEditing

  # La fiche de facturation, la même que celle du client d'une facture.
  CHAMPS_CONTACT = Administratio::InvoiceBuyersController::FIELDS
  CHAMPS_EN_LIGNE = %w[vat_number email].freeze
  PIECES_TIROIR = 8

  before_action :set_contact, only: %i[edit update champ]

  # Le répertoire est l'écran React (`/app/administratif/fournisseurs`, API `my/administratif/fournisseurs`) :
  # mêmes filtres (recherche, rôles, tri), mêmes totaux en pied, mêmes colonnes. La structure, l'exercice
  # (« toutes les années » devient `exercice=tous`), le tri et le contact ouvert (`piece`) sont ceux que la
  # garde retient : une structure ou un contact d'un autre hub ne s'emporte pas. Les rôles, eux, s'emportent
  # depuis la requête (la table les croise avec `AdministratioFournisseur::ROLES`).
  def index
    set_structure_filter
    @query = params[:q].presence
    @annee = annee_choisie
    @annees = annees_du_hub
    # 2026-11-01 — filtre multi-rôles (`roles[]`) et tri par colonne (`tri`, `sens`).
    @roles = Array(params[:roles]).map(&:to_s) & AdministratioFournisseur::ROLES
    @tri = params[:tri].presence_in(AdministratioFournisseur::TRIS.keys)
    @sens = @tri && params[:sens] == "asc" ? "asc" : "desc"
    return if redirige_vers_react(structure_id: @filter_structure&.id, exercice: (@annee || "tous"), tri: @tri, sens: (@sens if @tri),
                                  piece: current_hub.contacts.find_by(id: params[:piece])&.id)
    lignes = AdministratioFournisseur.repertoire(current_hub, structure: @filter_structure,
               periode: @annee && Date.new(@annee).all_year, q: @query, roles: @roles, tri: @tri, sens: @sens)
    # 2026-11-01 — plus de pagination : tout le répertoire, totaux en pied.
    @total_count = lignes.size
    @lignes = lignes
    @depenses_ht = lignes.sum(&:depenses_ht)
    @recettes_ht = lignes.sum(&:recettes_ht)
    @a_payer = lignes.sum(&:a_payer)
    @piece = current_hub.contacts.find_by(id: params[:piece]) if params[:piece].present?
  end

  # La page d'un fournisseur est le tiroir de l'écran React (ventilation par période, pôle et
  # catégorie, mouvements à rapprocher, toutes les pièces) ; le panneau (Turbo Frame) des listes
  # v1 reste servi. Le contact est celui que le HUB connaît (404 sinon), avant toute redirection.
  def show
    contact = current_hub.contacts.find(params[:id])
    return tiroir(contact: contact) if drawer_request?
    return if redirige_vers_react_fournisseur(id: contact.id)
    charger(contact: contact)
  end

  def par_nom
    nom = params[:nom].to_s.squish
    return redirect_to(administratio_fournisseurs_path) if nom.blank?
    if (contact = AdministratioFournisseur.contact_au_nom(current_hub, nom))
      return redirect_to administratio_fournisseur_path(contact, request.query_parameters.except("nom"))
    end
    return tiroir(nom: nom) if drawer_request?
    return if redirige_vers_react_fournisseur(nom: nom)
    charger(nom: nom)
    render :show
  end

  # La fiche de facturation du contact, DANS le panneau.
  def edit
    return redirect_to administratio_fournisseur_path(@contact) unless drawer_request?
    set_structure_filter
    render :edit, layout: false
  end

  def update
    set_structure_filter
    if @contact.update(params.require(:contact).permit(*CHAMPS_CONTACT))
      @annee = annee_choisie
      @fournisseur = AdministratioFournisseur.new(current_hub, contact: @contact, structure: @filter_structure, annee: @annee)
      charger_tiroir
      render_drawer_saved(@contact, "administratio/suppliers/tiroir")
    else
      render :edit, layout: false, status: :unprocessable_content
    end
  end

  # L'édition en ligne d'un champ de la fiche (n° de TVA, e-mail) depuis sa cellule.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    set_structure_filter
    ok = @contact.update(field => params[:value].to_s.strip.presence)
    erreur = ok ? nil : { field: field, message: "#{t("administratio.fournisseurs.colonnes.#{field}")} : #{@contact.errors.messages_for(field.to_sym).to_sentence}", valeur: params[:value] }
    @contact.reload unless ok
    flux = [ ligne_stream(@contact, enregistre: (field if ok), erreur: erreur) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if ok
    render turbo_stream: flux.compact, status: (ok ? :ok : :unprocessable_entity)
  end

  private

  # La structure et l'exercice sont ceux que la garde retient (jamais ceux d'un autre hub) ;
  # « toutes les années » (`annee` vide) devient `exercice=tous`.
  def redirige_vers_react_fournisseur(id: nil, nom: nil)
    set_structure_filter
    annee = annee_choisie
    redirige_vers_react(id: id, structure_id: @filter_structure&.id, exercice: (annee || "tous"), nom: nom)
  end

  def set_contact
    @contact = current_hub.contacts.find(params[:id])
  end

  # Le panneau d'un fournisseur : ses chiffres, sa fiche, ses dernières pièces.
  def tiroir(contact: nil, nom: nil)
    set_structure_filter
    @annee = annee_choisie
    @fournisseur = AdministratioFournisseur.new(current_hub, contact: contact, nom: nom, structure: @filter_structure, annee: @annee)
    charger_tiroir
    render :tiroir, layout: false
  end

  def charger_tiroir
    @dernieres = (@fournisseur.depenses.recent.limit(PIECES_TIROIR).to_a + @fournisseur.recettes.recent.limit(PIECES_TIROIR).to_a)
                   .sort_by { |p| [ p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) ] }
                   .reverse.first(PIECES_TIROIR)
  end

  # La rangée d'un contact, recalculée sur la période du tableau (structure et
  # année voyagent dans l'adresse de la cellule et du panneau).
  def ligne_stream(contact, **etat)
    annee = annee_param
    ligne = AdministratioFournisseur.repertoire(current_hub, structure: @filter_structure, periode: annee && Date.new(annee).all_year)
                                    .find { |l| l.contact&.id == contact.id }
    return nil unless ligne
    turbo_stream.replace(helpers.dom_id(contact, :rangee), partial: "administratio/suppliers/rangee",
                         locals: { l: ligne, periode: { structure_id: @filter_structure&.id, annee: annee || "" }.compact, courante: etat.delete(:courante), **etat })
  end

  def drawer_row_stream(contact) = ligne_stream(contact, courante: true)

  def charger(contact: nil, nom: nil)
    set_structure_filter
    @annee = annee_choisie
    @fournisseur = AdministratioFournisseur.new(current_hub, contact: contact, nom: nom,
                                                structure: @filter_structure, annee: @annee)
    @expenses = @fournisseur.depenses.recent.includes(:poles, :lines, :supplier_contact, allocations: :project)
                            .with_attached_documents.limit(PER_PAGE_PIECES).to_a
    @revenues = @fournisseur.recettes.recent.includes(:pole, :contact, :lines, allocations: :project).with_attached_documents
                            .limit(PER_PAGE_PIECES).to_a
    @expense_counts = reconciled_counts_for(@expenses)
    @expense_accounts = reconciled_accounts_for(@expenses)
    @revenue_counts = reconciled_counts_for(@revenues)
    @revenue_accounts = reconciled_accounts_for(@revenues)
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @picker_projects = projets_proposables # la cellule « Projet » (2026-11-01)
    @expense_category_labels = FinanceCategory.labels_for(current_hub, "expense")
    @revenue_category_labels = FinanceCategory.labels_for(current_hub, "revenue")
  end

  # 2026-10-22 — sans année demandée, celle de l'exercice de la barre ; « Toutes
  # les années » (valeur vide) reste un choix explicite.
  def annee_choisie
    return (exercice_periode && exercice_annee) unless params.key?(:annee)
    annee_param.tap { |a| aligner_exercice_sur(a) }
  end

  def annee_param
    a = params[:annee].to_i
    a if a.between?(2000, 2100)
  end

  def annees_du_hub
    (current_hub.expenses.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int")) +
     current_hub.revenues.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int")))
      .compact.uniq.sort.reverse
  end
end
