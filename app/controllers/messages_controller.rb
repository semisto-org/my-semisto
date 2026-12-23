class MessagesController < ApplicationController
  # #785 — publier un message ouvre le choix « qui est prévenu ». Sans lui, un
  # message publié n'arrivait dans la barre de notifications de PERSONNE.
  before_action :require_hub

  def new
    @board = visible_recording!("MessageBoard", params[:message_board_id])
    # Le composeur vit dans l'app React (`RedirectionReact`), sauf pour une session Academy ou un
    # outil éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@board)

    MessageCategory.seed_defaults!(@board.bucket)
    @categories = MySemisto::NouvellesDuMois.proposees(MessageCategory.where(bucket: @board.bucket).ordered.to_a,
                                                       Current.user)
    @members = @board.bucket.assignable_users.to_a
    @message = Message.new
  end

  def create
    board = visible_recording!("MessageBoard", params[:message_board_id])
    # #787 — programmer, c'est enregistrer un brouillon AVEC une date et une
    # DESTINATION. Le brouillon reste un brouillon : modifiable, annulable.
    # Même patron que le composeur de document (ISC-159), au mot près — deux
    # patrons différents pour le même geste auraient divergé.
    return schedule_draft(board) if params[:commit_action] == "schedule"

    # Parité interface ↔ API — la publication vit au modèle (`Message.post!`) :
    # catégorie par son objet (miroir compris), corps, références, abonnement,
    # trace et « qui est prévenu » (#785). `update` ne re-notifie pas.
    recording = Message.post!(board, creator: Current.user, title: message_params[:title],
                                     body: message_params[:body],
                                     category_id: message_params[:message_category_id],
                                     notify: params[:notify], notify_user_ids: params[:notify_user_ids]) do |rec|
      # Parité 1056 (« partout où l'on tape ») — le composer de message porte le
      # micro : la note arrive avec le corps, et update! fait tourner le garde
      # audio de HasVoiceNote sur le chemin d'écriture.
      if (voice_note = message_params[:voice_note]).present?
        rec.recordable.update!(voice_note: voice_note)
      end
    end
    redirect_to message_path(recording), notice: t("flash.messages.published")
  rescue Message::CategoryReserved
    redirect_to new_message_board_message_path(board), alert: t("flash.messages.news_admins_only")
  end

  def edit
    @message = visible_recording!("Message", params[:id])
    return unless editable!(@message)

    return redirect_to(ecran_react_de(@message)) if vers_react?(@message)

    @board = @message.parent
    MessageCategory.seed_defaults!(@message.bucket)
    @categories = MySemisto::NouvellesDuMois.proposees(MessageCategory.where(bucket: @message.bucket).ordered.to_a,
                                                       Current.user, garder: @message.recordable.message_category)
  end

  # Corriger un message publié. Le journal des modifications enregistre le
  # passage : la spine porte déjà `record_event!`, et « qui a changé quoi, quand »
  # est justement ce qui rend une correction acceptable en équipe.
  def update
    recording = visible_recording!("Message", params[:id])
    return unless editable!(recording)

    message = recording.recordable
    # Parité interface ↔ API — la correction vit au modèle (`Message#revise!`).
    message.revise!(actor: Current.user, attrs: message_params.slice(:title, :body, :message_category_id)) do
      # Ré-enregistrer remplace la note (has_one) ; la case « Retirer » la purge —
      # sans elle, une note publiée par erreur serait éternelle (impasse de 1re
      # utilisation). Une nouvelle note gagne sur la case cochée.
      if (voice_note = message_params[:voice_note]).present?
        message.update!(voice_note: voice_note)
      elsif message_params[:remove_voice_note] == "1"
        message.voice_note.purge
      end
    end
    redirect_to message_path(recording), notice: t("flash.messages.updated")
  rescue Message::CategoryReserved
    redirect_to edit_message_path(recording), alert: t("flash.messages.news_admins_only")
  end

  # ISC-14 — Épingler / Désépingler (bascule). Le cap ≤10 vit AU MODÈLE : ici
  # on ne fait que le dire proprement quand il refuse.
  def pin
    recording = visible_recording!("Message", params[:id])
    message = recording.recordable
    if message.pinned?
      message.unpin!
      redirect_to message_path(recording), notice: t("flash.messages.unpinned")
    else
      message.pin!(actor: Current.user)
      redirect_to message_path(recording), notice: t("flash.messages.pinned")
    end
  rescue ActiveRecord::RecordInvalid
    redirect_to message_path(recording), alert: t("flash.messages.pin_cap")
  end

  def show
    @message = visible_recording!("Message", params[:id])
    # La page d'un message vit dans l'app React (`RedirectionReact`), sauf pour une session Academy
    # ou un outil éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@message)

    @comments = @message.comments.includes(:recordable)
    @move_targets = current_hub.projects.active.where.not(id: @message.bucket_id).order(:name)
    # Un préchargement Turbo (survol du lien) n'est pas une lecture : sans
    # cette garde, « Vu par » nommerait quelqu'un qui n'a fait que passer la
    # souris sur le titre. Même règle que les pings (#871).
    @message.mark_read!(Current.user) unless requete_speculative?
  end

  private

  def schedule_draft(board)
    publish_at = scheduled_publication_time(params[:publish_at])
    return redirect_to(new_message_board_message_path(board), alert: t("flash.messages.schedule_needs_date")) if publish_at.nil?

    Draft.compose!(user: Current.user, hub: current_hub, kind: "message", destination: board,
                   title: message_params[:title], body: message_params[:body], publish_at: publish_at,
                   notify: params[:notify], notify_user_ids: params[:notify_user_ids])
    redirect_to message_board_path(board), notice: t("flash.messages.scheduled", at: l(publish_at, format: :short))
  end

  # ISC-159 — l'heure saisie est celle du HUB (`Draft.publish_time_in`).
  def scheduled_publication_time(raw) = Draft.publish_time_in(current_hub, raw)

  # « Modifier » vit dans l'app React (titre, catégorie, texte et fichiers
  # joints). La v1 garde ce que React n'a pas : la note vocale d'un message qui
  # en porte une, et les projets Academy.
  def vers_react?(recording)
    recording.bucket&.kind != "academy" && !recording.recordable.voice_note.attached? &&
      FilDuRecording.source_editable_avec_pieces?(recording.recordable.body)
  end

  def ecran_react_de(recording)
    return "/app/messages/#{recording.id}/edit" if recording.bucket.is_a?(Library)

    "/app/projets/#{recording.bucket_id}/messages/#{recording.id}/modifier"
  end

  # #793 — la garde d'édition, posée sur les DEUX portes (l'écran et l'écriture).
  # Une garde qui ne tiendrait que sur `edit` laisserait passer un PATCH direct.
  def editable!(recording)
    return true if recording.recordable.editable_by?(Current.user)

    redirect_to message_path(recording), alert: t("flash.messages.not_editable")
    false
  end

  def message_params
    params.require(:message).permit(:title, :message_category_id, :body, :voice_note, :remove_voice_note)
  end
end
