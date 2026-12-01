# #1160 — ENVOYER UN DEVIS AU PORTEUR. Une écriture, deux portes.
#
# Le geste vivait dans `Conceptio::QuotesController#send_to_holder!` : l'écran
# passait le devis à « Envoyé », posait l'événement d'activité, rapprochait le
# contact de son compte membre et expédiait le courriel — et l'API, elle, posait
# `status=sent` en attribut nu. Un devis « envoyé » que personne n'a reçu, sans
# trace au fil, et la page « Demandes » comptait un envoi de plus. C'est le
# contournement que ce fichier ferme : les deux portes appellent ICI.
#
# Sœur de `QuoteAcceptance` (même patron, même raison d'exister).
class QuoteDispatch
  # Un devis DÉJÀ ACCEPTÉ ne se renvoie pas (`Quote#sendable?`) : `send!` ferait
  # redescendre le statut en laissant la date d'acceptation, le nom du signataire
  # et la recette Administratio en place. Chaque porte traduit ce refus dans sa
  # langue — une alerte à l'écran, un 422 `already_accepted` à l'API.
  class NotSendable < StandardError; end

  # `holder` — le porteur à qui c'est parti, ou nil quand le design n'en a aucun
  # qui porte une adresse. Le geste reste possible sans porteur (le designer
  # remet le devis de la main à la main) mais il ne PRÉTEND pas avoir écrit à
  # quelqu'un : l'appelant lit ce nil et le dit.
  def self.call(recording, actor:, on: nil, notify: true)
    new(recording, actor: actor, on: on, notify: notify).call
  end

  def initialize(recording, actor:, on: nil, notify: true)
    @recording = recording
    @quote = recording.recordable
    @actor = actor
    @on = on
    @notify = notify
  end

  def call
    raise NotSendable unless @quote.sendable?

    # `sent_on` garde sa PREMIÈRE date : c'est elle qui fait courir la validité.
    @on ? @quote.send!(on: @on) : @quote.send!
    @recording.record_event!(actor: @actor, action: "quote_sent")

    holder = first_reachable_holder
    # Le rapprochement contact ↔ membre se fait ICI, au moment où il sert : le
    # lien du courriel et la porte du portail en dépendent tous les deux. Il vaut
    # même sans courriel (`notify: false`) — le portail, lui, s'ouvre quand même.
    holder&.ensure_member!
    ConceptioMailer.quote_to_holder(@recording, holder).deliver_later if holder && @notify
    holder
  end

  private

  def first_reachable_holder
    @recording.bucket.project_holders.primary_first.includes(contact: :member)
              .find { |h| h.contact&.email.present? }
  end
end
