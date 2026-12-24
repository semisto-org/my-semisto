# v2 : la sous-page « Réponses au formulaire » d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/answers`). Même lecture que l'écran v1
# `participant_lists/answers#show` : la question du type d'activité, puis une
# ligne par inscrit·e non annulé·e, dans l'ordre d'inscription.
class AcademySessionReponsesResource
  CHEMINS = Rails.application.routes.url_helpers

  class << self
    def call(page, user:)
      activity = page.activity
      list = page.list
      type = activity.training_type
      question = type&.registration_question.to_s.presence
      recs = list.children.where(recordable_type: "Participant").active
                 .includes(recordable: :contact).order(:created_at).to_a
                 .reject { |rec| rec.recordable.status == "cancelled" }
      {
        academy_session_answers: {
          id: list.id,
          entete: { session: AcademySessionResource.session(page), onglets: AcademySessionResource.onglets(page, false),
                    reglages: "/app/academy/sessions/#{list.id}/reglages" },
          question: question,
          referral_question: ReferralChannel.question,
          # Comme `@can_open_type` v1 : le gabarit du type ne s'ouvre qu'avec le grant.
          modifier_question: (type && user&.granted?("academio") ? "/app/academy/types/#{type.id}" : nil),
          export_url: CHEMINS.participant_list_answers_path(list, format: :csv),
          reponses: recs.map { |rec| ligne(rec, list, question) }
        }
      }
    end

    private

    def ligne(rec, list, question)
      pa = rec.recordable
      posee = pa.registration_question.presence
      {
        id: rec.id,
        nom: pa.contact.display_name,
        fiche: "/app/academy/sessions/#{list.id}/registrations/#{rec.id}",
        date_label: I18n.l(rec.created_at.to_date, format: :long),
        reponse: pa.registration_answer.presence,
        # null = question pas posée ; [] = posée, sans réponse.
        referral: pa.referral_labels,
        # La question a changé depuis cette inscription : on dit ce qui a été demandé.
        question_posee: (posee if posee && posee != question)
      }
    end
  end
end
