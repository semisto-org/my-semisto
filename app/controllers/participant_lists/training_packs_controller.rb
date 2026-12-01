module ParticipantLists
  # LES PACKS D'INSCRIPTION DE LA FORMATION (epic #1013, phase 2 ; ISC-842).
  #
  # Un pack est un lot de tarifs (ParticipantCategory) d'UNE formation vendu à prix
  # groupé, que le participant sélectionne à son inscription.
  #
  # Ils se sont d'abord gérés depuis un onglet de la lentille Academio — une SECONDE
  # liste de toutes les activités, un index dupliqué où l'on venait chercher une
  # activité pour lui poser un tarif (corrigé le 2026-07-14 : nesting sous
  # l'activité). La section vit maintenant sur la page de l'outil « Formation »,
  # mais ses écritures partaient encore dans le namespace `academio` : un membre du
  # projet écrivait dans une lentille dont il n'a pas forcément le grant. Elles
  # rentrent ici, dans l'outil, avec le reste.
  #
  # Le pack est un RECORDABLE composé sous la ParticipantList de la formation
  # (comme ParticipantCategory) : la liste est celle de l'URL, pas une liste
  # cherchée à la volée — c'est ce qui rend l'isolation structurelle.
  #
  # La garde est celle de la spine — `visible_recording!` : appartenance au projet,
  # isolation de hub, un 404 pour tout le reste. Aucun `InterfaceGrant` (ISC-838).
  class TrainingPacksController < ApplicationController
    before_action :require_hub
    before_action :set_list

    def create
      pack_rec = TrainingPack.add_to!(@list, creator: Current.user, attributes: pack_params)
      pack_rec.recordable.sync_items!(params[:items]&.to_unsafe_h)
      redirect_to sous_page_path, notice: t("flash.training_packs.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to sous_page_path, alert: e.record.errors.full_messages.to_sentence
    end

    # #975 — ON N'ÉCRIT QUE CE QUE LE FORMULAIRE A ENVOYÉ : la règle (et son histoire)
    # vit au modèle, `TrainingPack#update_from!`, partagée avec l'API.
    def update
      pack_recording(params[:id]).recordable.update_from!(pack_params, items: params[:items])
      redirect_to sous_page_path, notice: t("flash.training_packs.updated")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to sous_page_path, alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      pack_recording(params[:id]).trash!
      redirect_to sous_page_path, notice: t("flash.training_packs.deleted")
    end

    # Flux d'inscription — le participant sélectionne le pack (recette engagée).
    def add_selection
      pack = pack_recording(params[:id]).recordable
      participant = participant_in_activity(params.require(:participant_id))
      participant.registration_packs.create!(training_pack: pack)
      redirect_to sous_page_path, notice: t("flash.registration_packs.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to sous_page_path, alert: e.record.errors.full_messages.to_sentence
    end

    def remove_selection
      pack = pack_recording(params[:id]).recordable
      pack.registration_packs.find(params[:registration_pack_id]).destroy
      redirect_to sous_page_path, notice: t("flash.registration_packs.deleted")
    end

    private

    # La liste de l'URL EST le parent des packs. Un outil `participant_list` posé
    # sur un cercle n'a pas de packs de formation : la section n'existe que pour une
    # activité `kind: academy`.
    def set_list
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    def pack_params = params.require(:training_pack).permit(*TrainingPack::EDITABLE_FIELDS)

    # Recording d'un pack DE CETTE FORMATION (le nesting est la garde : un pack d'une
    # autre activité, ou d'un autre hub, est introuvable → 404).
    def pack_recording(id)
      visible_recordings
        .where(recordable_type: "TrainingPack", bucket_id: @activity.id)
        .find(id)
    end

    def participant_in_activity(participant_recording_id)
      visible_recordings.active
                        .where(recordable_type: "Participant", bucket_id: @activity.id)
                        .find(participant_recording_id).recordable
    end

    # On revient aux Réglages de la formation : c'est là que la section « Packs »
    # vit, sous les tarifs. Une liste hors formation retombe sur sa page.
    def sous_page_path
      @activity.academy? ? edit_project_training_path(@activity, anchor: "activity-packs") : participant_list_path(@list)
    end
  end
end
