# Administratio — les ASSEMBLÉES GÉNÉRALES du hub (Epic #355, P5) : liste
# antichronologique avec la prochaine AG mise en avant, CRUD + documents attachés
# (convocation, PV, comptes…). Hub-scopé via `current_hub.general_assemblies`.
class Administratio::GeneralAssembliesController < Administratio::BaseController
  before_action :set_assembly, only: %i[edit update destroy purge_document]
  # #405 — le formulaire propose la structure porteuse (y compris au ré-affichage
  # après erreur de validation).
  before_action :set_structure_filter, only: %i[new create edit update]

  def index
    # #405 — chaque structure tient sa propre AG : filtre optionnel, et la liste
    # porte le badge de la structure dès que le hub en compte plusieurs.
    set_structure_filter
    @next_assembly = GeneralAssembly.next_for(current_hub, structure: @filter_structure)
    scope = current_hub.general_assemblies.reverse_chronological
    scope = scope.where(structure_id: @filter_structure.id) if @filter_structure
    @assemblies = scope.where.not(id: @next_assembly&.id).includes(:structure).with_attached_documents
  end

  def new
    @assembly = current_hub.general_assemblies.new(held_on: Date.current)
  end

  def create
    current_hub.general_assemblies.create!(assembly_params)
    redirect_to administratio_general_assemblies_path, notice: t("flash.administratio_general_assemblies.created")
  rescue ActiveRecord::RecordInvalid => e
    @assembly = e.record
    render :new, status: :unprocessable_entity
  end

  def edit; end

  def update
    # `documents:` en param AJOUTE des fichiers (attach), il ne remplace pas ceux
    # déjà attachés — la suppression passe par `purge_document`, explicitement.
    new_documents = Array(params.dig(:general_assembly, :documents)).select(&:present?)
    @assembly.update!(assembly_params.except(:documents))
    @assembly.documents.attach(new_documents) if new_documents.any?
    redirect_to administratio_general_assemblies_path, notice: t("flash.administratio_general_assemblies.updated")
  rescue ActiveRecord::RecordInvalid => e
    @assembly = e.record
    render :edit, status: :unprocessable_entity
  end

  def destroy
    # Priorité 4 — une AG qui a approuvé des comptes ne se supprime pas.
    if @assembly.destroy
      redirect_to administratio_general_assemblies_path, notice: t("flash.administratio_general_assemblies.deleted")
    else
      redirect_to administratio_general_assemblies_path, alert: @assembly.errors.full_messages.to_sentence
    end
  end

  # Supprime UN document attaché (l'AG reste).
  def purge_document
    document = @assembly.documents.find(params[:document_id])
    document.purge_later
    redirect_to edit_administratio_general_assembly_path(@assembly), notice: t("flash.administratio_general_assemblies.document_deleted")
  end

  private

  def set_assembly
    @assembly = current_hub.general_assemblies.find(params[:id])
  end

  def assembly_params
    # `structure_id` est permis sans garde ici : l'appartenance au hub est validée
    # par le modèle (`BelongsToStructure#structure_in_hub`, ISC-204).
    params.require(:general_assembly).permit(:held_on, :title, :notes, :structure_id, documents: [])
  end
end
