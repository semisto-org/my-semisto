# La note vocale du CORPS d'un message ou d'un document (v1 `messages#new/edit`,
# `documents#new/edit`, `shared/_voice_recorder`) : le `signed_id` d'un envoi
# direct réservé par CETTE personne pour CE hub (`voice_note`), ou la demande de
# retirer celle qui est là (`remove_voice_note`). Même borne et même type que
# la note d'un commentaire (`RecordingsController#comments`) ; le type est aussi
# gardé par le modèle (`HasVoiceNote`). La note est lue et vérifiée AVANT
# d'écrire quoi que ce soit : on ne publie pas un message pour l'annuler ensuite.
module BodyVoiceNote
  extend ActiveSupport::Concern

  MAX_VOICE_NOTE = 25.megabytes

  # Un refus qui parle de la note, pas du texte : le champ de l'erreur le dit.
  class RefusedError < ApiDirectUpload::Refused; end

  private

  def requested_voice_note(hub)
    return nil if params[:voice_note].blank?

    note = ApiDirectUpload.blob_for!(params[:voice_note], user: Current.user, hub: hub)
    raise RefusedError, "voice_note_too_large" if note.byte_size > MAX_VOICE_NOTE

    # Le type DÉCLARÉ par l'envoi direct est celui du client : on le remplace par
    # celui des octets (sans rien écrire) avant de juger, comme le fera le modèle
    # à l'attache. Un MediaRecorder `video/webm` passe, un PDF annoncé `audio/webm` non.
    note.identify_without_saving
    type = note.content_type.to_s
    raise RefusedError, "invalid_voice_note" unless type.start_with?("audio/") || HasVoiceNote::ACCEPTED_AUDIO_TYPES.include?(type)

    note
  rescue RefusedError
    raise
  rescue ApiDirectUpload::Refused => e
    raise RefusedError, e.code
  end

  # Une note que le modèle refuse malgré tout (`HasVoiceNote`) : 422 sur le champ
  # de la note, jamais un 500. Toute autre erreur de validation remonte.
  def note_validation_refusal(error)
    raise error unless error.record.errors.include?(:voice_note)

    render_error("invalid_voice_note", :unprocessable_content, field: "voice_note")
  end

  def remove_voice_note? = ActiveModel::Type::Boolean.new.cast(params[:remove_voice_note]) || false
end
