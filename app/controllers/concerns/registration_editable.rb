# #1016 — la fiche d'inscription (`participants/edit`) est écrite par DEUX
# contrôleurs : `ParticipantsController#edit` (l'écran) et
# `Participants::ContactsController#update` (le bloc « Coordonnées », qui la
# re-rend telle quelle quand le contact est refusé — doublon d'e-mail). Le
# chargement vit ici pour que les deux voient exactement le même écran.
#
# Résolution par le PARTICIPANT VISIBLE (`visible_recording!`) : aucun des deux
# chemins n'accepte un identifiant d'objet libre — ni de contact, ni de paiement.
module RegistrationEditable
  extend ActiveSupport::Concern

  private

  def load_registration!(id)
    @recording = visible_recording!("Participant", id)
    @participant = @recording.recordable
    @list = @recording.parent
    @categories = @list.children.where(recordable_type: "ParticipantCategory").active
    # Paylink : le paiement en attente le plus récent (s'il existe) et son lien.
    @pending_payment = @participant.payments.where(status: "pending").order(:created_at).last
    # Les paiements de l'inscription, du plus ancien au plus récent — et le geste de rembourser.
    @payments = @participant.payments.order(:created_at)
    # #1018 (ISC-857) — CE QUE CETTE PERSONNE A REÇU. La question « je n'ai rien
    # reçu » se pose personne par personne : sa réponse doit être sur SA fiche,
    # pas seulement dans le journal de la formation. Du plus récent au plus
    # ancien, comme le journal.
    @deliveries = AcademyEmailDelivery.where(participant: @participant).includes(:schedule_entry).recent_first.to_a
    @recording
  end
end
