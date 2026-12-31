# LES DOCUMENTS DE LA FORMATION — la sous-page « Documents » de l'outil
# Formation (#1015 ; ISC-850/851).
#
# Un support de cours, une liste de matériel, un plan d'accès : jusqu'ici ces
# fichiers ne se déposaient QUE depuis le portail My Semisto, par un formateur.
# Mohammad, qui coordonne les formations, devait sortir de Terranova pour poser
# un PDF sur sa propre activité — et la valeur `uploaded_by: "team"` du modèle
# n'était produite par aucun écran interne.
#
# La règle Michael du 2026-09-01 (epic #1013) : ce qu'un coordinateur doit faire
# dans le cadre de sa fonction se fait depuis l'outil « Formation » du projet,
# PAR APPARTENANCE AU PROJET, sans aucun `InterfaceGrant`. La garde est donc
# `visible_recording!` — la spine : appartenance au projet, isolation de hub, et
# un 404 (jamais un 403) pour tout le reste.
#
# Le dépôt lui-même n'est pas écrit ici : il vit dans `TrainingDocumentDeposit`,
# partagé avec le portail. Le retrait n'est pas une destruction : c'est
# `recording.trash!`, la corbeille de la spine, d'où le document se restaure.
class TrainingDocumentsController < ApplicationController
  before_action :require_hub
  before_action :set_list

  # v2 : la sous-page « Documents » est en React (`/app/academy/sessions/:id/documents`,
  # API `/api/v1/my/academy/sessions/:id/documents`) : les généraux d'abord, puis
  # une section par séance. Cette adresse y mène, après la même garde (404 pour un
  # non-membre ou un autre hub).
  def index
    flash.keep # le message d'un dépôt, d'un renommage ou d'un retrait passe à l'écran React
    redirect_to helpers.academy_session_v2_path(@list, "documents")
  end

  # Dépôt multi-fichiers. `uploaded_by: "team"` vient du cœur partagé : c'est
  # l'équipe qui pose depuis l'app interne.
  def create
    result = TrainingDocumentDeposit.call(
      activity: @activity, uploader: Current.user,
      files: params[:files], session_id: params[:session_id], name: params[:name]
    )

    if result.ok?
      redirect_to sous_page_path, notice: t("training.documents.added", count: result.count)
    else
      redirect_to sous_page_path, alert: result.error_message
    end
  end

  # Renommer — `TrainingDocument#rename!` (nom du recordable ET titre du
  # recording, ensemble), partagé avec l'API.
  def update
    name = params.require(:training_document).permit(:name)[:name]

    if find_recording!.recordable.rename!(name)
      redirect_to sous_page_path, notice: t("training.documents.renamed")
    else
      redirect_to sous_page_path, alert: t("training.documents.name_required")
    end
  end

  # Retirer = mettre à la CORBEILLE de la spine (`trash!`), jamais détruire. Le
  # document sort de la liste et du portail, et se restaure depuis la corbeille
  # du projet (règle Michael du 2026-08-05 : une destruction se confirme, et
  # celle-ci n'en est pas une — la confirmation dit quand même ce qui part).
  def destroy
    find_recording!.trash!
    redirect_to sous_page_path, notice: t("training.documents.deleted")
  end

  private

  # La page de l'outil, et son projet. `visible_recording!` porte tout l'accès :
  # un non-membre d'un projet `invite_only` et un utilisateur d'un autre hub
  # obtiennent le même 404 opaque.
  def set_list
    @list = visible_recording!("ParticipantList", params[:participant_list_id])
    @activity = @list.bucket
    # Un outil Participants posé sur un cercle n'a pas de documents de
    # FORMATION : la sous-page n'existe que pour une activité `kind: academy`.
    raise ActiveRecord::RecordNotFound unless @activity.academy?
  end

  # Scoping par bucket : un document d'une AUTRE activité est introuvable ici.
  def find_recording!
    Recording.active.find_by!(id: params[:id], recordable_type: "TrainingDocument", bucket_id: @activity.id)
  end

  def sous_page_path = participant_list_documents_path(@list)
end
