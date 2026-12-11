# Administratio — les SUBSIDES d'une structure (audit comptable 2026-10-20,
# priorité 6, partie 2) : la liste avec ce qui reste à recevoir et à justifier,
# la fiche d'un subside, et le geste qui y relie ses tranches (recettes) et ses
# dépenses justifiées. Tout le calcul vit dans `Subsidy`.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, totaux en pied. Un subside s'ouvre et se modifie dans le panneau
# latéral (Administratio::DrawerEditing) ; titre, référence, statut, montant
# accordé et dates se corrigent aussi depuis leur cellule (`champ`).
class Administratio::SubsidiesController < Administratio::BaseController
  include Administratio::DrawerEditing

  CHAMPS_EN_LIGNE = %w[title reference status granted decided_on report_due_on].freeze
  DATES = %w[decided_on report_due_on].freeze

  before_action :set_subsidy, only: %i[show edit update destroy link unlink champ]

  def index
    set_structure_filter(required: true)
    @structure = @filter_structure
    @piece = current_hub.subsidies.find_by(id: params[:piece]) if params[:piece].present?
    # La liste est l'écran React (`/app/administratif/subsides`) : la structure est celle du hub que la garde
    # vient de retenir, le subside ouvert un subside du hub (jamais un id d'ailleurs).
    return if redirige_vers_react(structure_id: @structure&.id, piece: @piece&.id)

    @subsidies = current_hub.subsidies.where(structure: @structure).includes(:funder, :revenues, :expenses, :project, :pole).ordered.to_a
  end

  # La fiche d'un subside est le tiroir React ; le panneau (Turbo Frame) reste servi.
  def show
    return if !turbo_frame_request? && redirige_vers_react(id: @subsidy.id, structure_id: @subsidy.structure_id)

    @filter_structures = current_hub.structures.ordered
    @filter_structure = @structure = @subsidy.structure
    load_pieces
  end

  # Une cellule du tableau. Mêmes validations que le formulaire.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    brut = params[:value].to_s.strip
    valeur = case field
    when "granted" then montant_borne(brut) || :invalide
    when *DATES then (brut.presence && Date.iso8601(brut) rescue :invalide)
    else brut
    end
    attribut = field == "granted" ? "granted_cents" : field
    message = if valeur == :invalide
      field == "granted" ? t("administratio.liste.en_ligne.montant_invalide") : t("errors.messages.invalid")
    elsif !@subsidy.update(attribut => valeur)
      @subsidy.errors.messages_for(attribut.to_sym).to_sentence.presence || @subsidy.errors.full_messages.to_sentence
    end
    @subsidy.reload if message
    erreur = ({ field: field, message: "#{t("administratio.subsidies.tableau.colonnes.#{field}")} : #{message}", valeur: params[:value] } if message)
    flux = [ turbo_stream.replace(helpers.dom_id(@subsidy, :rangee), partial: "rangee",
                                  locals: { subsidy: @subsidy, courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur }) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  def new
    structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
    # « Nouveau subside » est le tiroir `?piece=nouveau` de la liste React, pour cette structure.
    return if !turbo_frame_request? && redirige_vers_react(structure_id: structure&.id)

    @subsidy = current_hub.subsidies.new(structure: structure, status: "granted")
    load_choices
  end

  def create
    @subsidy = current_hub.subsidies.new(subsidy_params)
    if @subsidy.save
      redirect_to administratio_subsidy_path(@subsidy), notice: t("administratio.subsidies.created")
    else
      load_choices
      render :new, status: :unprocessable_content
    end
  end

  # « Modifier » est le formulaire du tiroir React (`?piece=<id>&mode=modifier`) ; le panneau (Turbo Frame) reste servi.
  def edit
    return if !turbo_frame_request? && redirige_vers_react(id: @subsidy.id, structure_id: @subsidy.structure_id)

    load_choices
  end

  def update
    if @subsidy.update(subsidy_params)
      if drawer_request?
        load_pieces
        return render_drawer_saved(@subsidy, "administratio/subsidies/show")
      end
      redirect_to administratio_subsidy_path(@subsidy), notice: t("administratio.subsidies.saved")
    else
      load_choices
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @subsidy.destroy!
    redirect_to administratio_subsidies_path(structure_id: @subsidy.structure_id), notice: t("administratio.subsidies.deleted")
  end

  # Relier des recettes (tranches) ou des dépenses (justifiées) au subside.
  def link
    pieces = pieces_scope.where(id: Array(params[:ids]), subsidy_id: nil)
    count = 0
    pieces.each { |piece| count += 1 if piece.update(subsidy: @subsidy) }
    redirect_to administratio_subsidy_path(@subsidy, anchor: params[:kind]), notice: t("administratio.subsidies.linked", count: count)
  end

  def unlink
    piece = pieces_scope.where(subsidy_id: @subsidy.id).find(params[:piece_id])
    if piece.update(subsidy: nil)
      redirect_to administratio_subsidy_path(@subsidy, anchor: params[:kind]), notice: t("administratio.subsidies.unlinked")
    else
      redirect_to administratio_subsidy_path(@subsidy, anchor: params[:kind]), alert: piece.errors.full_messages.to_sentence
    end
  end

  private

  def set_subsidy = @subsidy = current_hub.subsidies.find(params[:id])

  def rangee_locals(subsidy) = { subsidy: subsidy }

  def load_pieces
    @revenues = @subsidy.revenues.order(Arel.sql("COALESCE(date, created_at::date)")).to_a
    @expenses = @subsidy.expenses.order(Arel.sql("COALESCE(invoice_date, created_at::date)")).to_a
  end

  def pieces_scope = params[:kind] == "expenses" ? current_hub.expenses : current_hub.revenues

  def load_choices
    @structures = current_hub.structures.ordered
    @contacts = current_hub.contacts.order(:organisation_name, :last_name, :first_name)
    @projects = current_hub.projects.order(:name)
    @poles = current_hub.poles.order(:position, :label)
  end

  def subsidy_params
    attrs = params.require(:subsidy).permit(:structure_id, :funder_id, :funder_name, :title, :reference, :project_id, :pole_id,
                                            :status, :granted, :decided_on, :period_starts_on, :period_ends_on,
                                            :report_due_on, :reported_on, :notes).to_h
    attrs["granted_cents"] = montant_borne(attrs.delete("granted")) || 0 if attrs.key?("granted")
    %w[funder_id project_id pole_id].each { |k| attrs[k] = attrs[k].presence if attrs.key?(k) }
    attrs
  end
end
