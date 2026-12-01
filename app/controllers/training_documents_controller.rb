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

  # La liste : les GÉNÉRAUX d'abord (ce qui vaut pour toute la formation), puis
  # une section par séance dans l'ordre CHRONOLOGIQUE — on lit une formation
  # Week-end 1 → 2 → 3. Dans chaque groupe, `uploaded_at desc` (parité legacy).
  def index
    documents = TrainingDocuments.for(@activity)
    par_seance = documents.group_by(&:schedule_entry_id)
    generaux = par_seance.delete(nil) || []
    @sessions = chronological_sessions
    @documents_by_session = par_seance
    @total_count = documents.size
    # Les séances qui n'ont AUCUN document ne font pas de section vide : la page
    # dirait « rien ici » huit fois de suite au lieu de montrer ce qu'elle a.
    @sessions_with_documents = @sessions.select { |rec| par_seance.key?(rec.recordable_id) }
    # Une séance mise à la corbeille ne doit pas emporter SES documents hors de
    # l'écran : ils sont toujours actifs, donc toujours servis par le portail et
    # par l'API. Ce qui n'a plus de séance visible retombe dans « Généraux »
    # plutôt que de disparaître d'ici sans que rien ne le dise.
    orphelins = par_seance.except(*@sessions.map(&:recordable_id)).values.flatten
    @general_documents = (generaux + orphelins).sort_by { |d| -d.uploaded_at.to_i }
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
    nom = params.require(:training_document).permit(:name)[:name]

    if find_recording!.recordable.rename!(nom)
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

  # Les séances de l'activité, dans l'ordre chronologique — le même ordre que la
  # page de l'outil, pour qu'on retrouve ses repères d'un écran à l'autre.
  def chronological_sessions
    visible_recordings.active
                      .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                      .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                      .order(Arel.sql("se.starts_at ASC NULLS LAST, recordings.id ASC"))
                      .preload(:recordable)
                      .to_a
  end

  def sous_page_path = participant_list_documents_path(@list)
end
