# La note vocale du CORPS d'un message ou d'un document (v1 `messages#new/edit`,
# `documents#new/edit`, `shared/_voice_recorder`) : le `signed_id` d'un envoi
# direct réservé par CETTE personne pour CE hub (`voice_note`), ou la demande de
# retirer celle qui est là (`remove_voice_note`). Même borne et même type que
# la note d'un commentaire (`RecordingsController#comments`) ; le type est aussi
# gardé par le modèle (`HasVoiceNote`). La note est lue et vérifiée AVANT
# d'écrire quoi que ce soit : on ne publie pas un message pour l'annuler ensuite.
module NoteVocaleDuCorps
  extend ActiveSupport::Concern

  NOTE_VOCALE_MAX = 25.megabytes

  # Un refus qui parle de la note, pas du texte : le champ de l'erreur le dit.
  class Refusee < ApiDirectUpload::Refused; end

  private

  def note_vocale_demandee(hub)
    return nil if params[:voice_note].blank?

    note = ApiDirectUpload.blob_for!(params[:voice_note], user: Current.user, hub: hub)
    raise Refusee, "voice_note_too_large" if note.byte_size > NOTE_VOCALE_MAX

    type = note.content_type.to_s
    raise Refusee, "invalid_voice_note" unless type.start_with?("audio/") || HasVoiceNote::ACCEPTED_AUDIO_TYPES.include?(type)

    note
  rescue Refusee
    raise
  rescue ApiDirectUpload::Refused => e
    raise Refusee, e.code
  end

  def retirer_la_note_vocale? = ActiveModel::Type::Boolean.new.cast(params[:remove_voice_note]) || false
end
