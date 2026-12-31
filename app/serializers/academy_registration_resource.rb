# v2 : la fiche d'UNE inscription d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/registrations/:registration_id`), lue comme
# l'écran v1 `participants#edit` (`RegistrationEditable#load_registration!`) :
# coordonnées du contact, inscription (statut, tarif, covoiturage, départ,
# consentement photo, note interne), paiements et remboursement, lien de
# paiement, e-mails reçus et renvoi de la confirmation, réponses au formulaire.
#
# DONNÉES PERSONNELLES : rien de plus que ce que la v1 montre à la même personne.
# `writable` faux : la personne ne fait que lire la session, l'écran n'offre aucun
# geste (les écritures répondent de toute façon 403 `read_only_project`).
class AcademyRegistrationResource
  PATHS = Rails.application.routes.url_helpers

  class << self
    def call(recording, writable:, user:, base_url:)
      participant = recording.recordable
      list = recording.parent
      contact = participant.contact
      contacts = user&.granted?("contacto")
      helpers = ApplicationController.helpers
      {
        registration: {
          id: recording.id,
          # Pour un outil Participants hors session, `url` est la liste du projet (`tool` dit le projet).
          session: { id: list.id, name: recording.bucket.name,
                     url: recording.bucket.academy? ? "/app/academy/sessions/#{list.id}" : "/app/projects/#{recording.bucket_id}/participants/#{list.id}" },
          tool: recording.bucket.academy? ? nil : { project: { id: recording.bucket_id, name: recording.bucket.name }, title: list.title.presence || I18n.t("academio.participants_title") },
          writable: writable,
          contact: {
            id: contact.id,
            name: contact.display_name,
            first_name: contact.first_name, last_name: contact.last_name,
            email: contact.email, phone: contact.phone, region: contact.region,
            organisations: contact.linked_organisations.map(&:display_name).compact_blank,
            contacts_url: contacts ? "/app/contacts/#{contact.id}" : nil,
            can_merge: contacts ? true : false
          },
          fields: {
            status: participant.status,
            participant_category_id: participant.participant_category&.recording&.id,
            carpooling: participant.carpooling.presence || "none",
            departure_postal_code: participant.departure_postal_code,
            departure_city: participant.departure_city,
            departure_country: participant.departure_country,
            photo_consent: participant.photo_consent ? true : false,
            internal_note_html: participant.internal_note&.body&.to_html.to_s
          },
          options: {
            statuses: Participant::STATUSES.map { |s| { value: s, label: I18n.t("academio.participant_status.#{s}", default: s.humanize) } },
            carpoolings: Participant::CARPOOLINGS.map { |c| { value: c, label: I18n.t("academio.carpooling.#{c}", default: c.humanize) } },
            categories: categories(list, participant)
          },
          money: { expected_cents: participant.expected_cents, paid_cents: participant.paid_cents },
          payments: participant.payments.order(:created_at, :id).map { |p| payment(p) },
          payment_choice: payment_choice(participant),
          pending_payment: pending(participant, base_url),
          emails: {
            # Le journal de la session, déjà filtré sur cette personne (onglet E-mails v2).
            journal_url: recording.bucket.academy? ? "/app/academy/sessions/#{list.id}/emails?participant=#{recording.id}" : nil,
            can_resend: contact.email.present?,
            sent: AcademyEmailDelivery.where(participant: participant).includes(schedule_entry: :recording).recent_first.map do |d|
              { id: d.id, kind: d.kind, label: I18n.t("training.emails.kinds.#{d.kind}", default: d.kind.to_s),
                class_session: helpers.training_email_session_label(d.schedule_entry), manual: d.manual ? true : false,
                sent_at: d.sent_at&.iso8601 }
            end
          },
          answers: {
            source: participant.source,
            source_label: I18n.t("academio.form_answers.sources.#{participant.source}", default: participant.source.to_s),
            membership_opt_in: participant.membership_opt_in ? true : false,
            newsletter_opt_in: participant.newsletter_opt_in ? true : false,
            terms_accepted_at: participant.terms_accepted_at&.iso8601,
            question: participant.registration_question.presence,
            answer: participant.registration_answer.presence,
            referral_question: ReferralChannel.question,
            referral: participant.referral_labels,
            fields: helpers.participant_form_answers(participant).map { |label, value| { label: label, value: value.to_s } },
            form_empty: participant.form_data.blank?
          }
        }
      }
    end

    # Un paiement de l'inscription et ce qui peut lui arriver : `refund` dit le geste
    # possible (`stripe` émis chez Stripe, `manual` à marquer après un virement de
    # retour fait depuis la banque), null quand il n'est pas encaissé.
    # Les tarifs actifs de la session, PLUS le tarif actuel de l'inscription s'il a
    # été archivé ou mis à la corbeille : sans lui, la liste s'afficherait vide et
    # enregistrer détacherait le tarif sans qu'on l'ait demandé.
    def categories(list, participant)
      rows = list.children.where(recordable_type: "ParticipantCategory").active.includes(:recordable).to_a
      current = participant.participant_category&.recording
      rows << current if current && rows.none? { |c| c.id == current.id }
      rows.map do |c|
        label = c.recordable.label
        label = I18n.t("academio.registration.inactive_category", label: label) unless c.status == "active"
        { id: c.id, label: label }
      end
    end

    def payment(p)
      {
        id: p.id, amount_cents: p.amount_cents,
        kind: p.kind, kind_label: I18n.t("academio.payments.kind.#{p.kind}", default: p.kind.to_s),
        status: p.status, status_label: I18n.t("academio.payments.status.#{p.status}", default: p.status.to_s),
        paid_at: p.paid_at&.iso8601, refunded_at: p.refunded_at&.iso8601,
        stripe: p.stripe?,
        refund: p.paid? ? (p.stripe? ? "stripe" : "manual") : nil
      }
    end

    # 2026-12-22 : ce que la personne a choisi au formulaire (virement, carte,
    # Bancontact ; totalité, acompte, plusieurs fois). Nul pour une inscription
    # saisie à la main, qui n'a rien choisi.
    def payment_choice(participant)
      data = participant.form_data.presence || {}
      method = data["payment_method"].to_s.presence
      type = data["payment_type"].to_s.presence
      return nil unless method || type

      { method: method, method_label: method && I18n.t("academio.payment_choice.methods.#{method}", default: method),
        type: type, type_label: type && I18n.t("academio.payment_choice.types.#{type}", default: type) }
    end

    # Le paiement en attente le plus récent et son lien public, comme la v1.
    # `stripe` dit où il en est chez Stripe (Academio::CheckoutState) : page
    # jamais ouverte, ouverte, expirée, ou virement validé avec l'IBAN et la
    # référence donnés à la personne.
    def pending(participant, base_url)
      p = participant.payments.where(status: "pending").order(:created_at, :id).last
      # `cancellable` : un lien d'échéance se gère dans l'échéancier, pas ici.
      p && { id: p.id, amount_cents: p.amount_cents, url: "#{base_url}#{PATHS.public_payment_path(p.pay_token)}",
             cancellable: p.payment_installment.nil?, stripe: stripe_state(p) }
    end

    def stripe_state(payment)
      state = Academio::CheckoutState.for(payment)
      i = state.instructions
      { status: state.status, method: state.method,
        method_label: state.method && I18n.t("academio.payment_choice.methods.#{state.method}"),
        instructions: i && { iban: i.iban, bic: i.bic, account_holder: i.account_holder, reference: i.reference,
                             amount_cents: i.amount_cents, hosted_url: i.hosted_url } }
    end
  end
end
