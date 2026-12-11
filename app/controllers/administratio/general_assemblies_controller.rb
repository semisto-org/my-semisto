# Administratio — les ASSEMBLÉES GÉNÉRALES du hub (Epic #355, P5) : liste
# antichronologique avec la prochaine AG mise en avant, CRUD + documents attachés
# (convocation, PV, comptes…). Hub-scopé via `current_hub.general_assemblies`.
class Administratio::GeneralAssembliesController < Administratio::BaseController
  before_action :set_assembly, only: %i[edit update destroy purge_document]
  # #405 — le formulaire propose la structure porteuse (y compris au ré-affichage
  # après erreur de validation).
  before_action :set_structure_filter, only: %i[new create edit update]

  def index
    # La liste est en React (`/app/administratif/assemblees`) : chaque structure tient sa
    # propre AG, le filtre est celui du hub (une structure d'ailleurs ne s'emporte pas).
    set_structure_filter
    redirige_vers_react(structure_id: @filter_structure&.id)
  end

  def new
    # « Nouvelle assemblée » est le tiroir de la liste React (`?piece=nouvelle`) ; la structure est celle
    # que le filtre a retenue (jamais celle d'un autre hub). Un échec d'enregistrement (`create`) rend
    # toujours le formulaire v1.
    return if redirige_vers_react(structure_id: @filter_structure&.id)

    @assembly = current_hub.general_assemblies.new(held_on: Date.current)
  end

  def create
    current_hub.general_assemblies.create!(assembly_params)
    redirect_to administratio_general_assemblies_path, notice: t("flash.administratio_general_assemblies.created")
  rescue ActiveRecord::RecordInvalid => e
    @assembly = e.record
    render :new, status: :unprocessable_entity
  end

  # « Modifier » est le tiroir de l'AG dans la liste React (`?piece=`), avec la structure de CETTE AG (la liste
  # ne montre que celles de la structure choisie). Un échec de `update` rend toujours le formulaire v1.
  def edit
    redirige_vers_react(id: @assembly.id, structure_id: @assembly.structure_id)
  end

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
