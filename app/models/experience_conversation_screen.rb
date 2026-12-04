# v2 : le fil relais du formateur avec UN inscrit, ce que rend
# `MySemisto::ExperienceController#conversation` (`experience/conversation`) :
# les messages dans les deux sens (le texte gardé, les pièces jointes
# transmises par e-mail seulement), et le formulaire pour lui écrire. Aucune
# adresse n'apparaît, ni celle de l'inscrit·e ni celle du relais.
class ExperienceConversationScreen
  attr_reader :relay

  def initialize(proposal, relay)
    @proposal = proposal
    @relay = relay
  end

  def as_json(*)
    activity = @proposal.project
    name = relay.participant_name
    {
      id: relay.id,
      activity_id: activity.id,
      title: t("title", name: name),
      subtitle: "#{activity.name} · #{I18n.l(@proposal.experience_slot.date, format: '%A %-d %B %Y').capitalize}",
      back: { label: t("back"), href: "/app/member/experience/#{activity.id}" },
      empty: t("empty"),
      messages: relay.experience_messages.chronological.last(100).map do |m|
        {
          id: m.id,
          direction: m.direction,
          author: if m.to_trainer? then t("from_participant", name: name)
                  elsif m.by_coordination? then t("from_coordination")
                  else t("from_you")
                  end,
          date: I18n.l(m.created_at, format: :short),
          subject: m.subject.presence,
          body: m.body,
          attachments: m.attachments_count.positive? ? t("attachments", count: m.attachments_count) : nil
        }
      end,
      form: {
        title: t("new"), hint: t("hint", name: name),
        subject_label: t("subject"), body_label: t("body"), send_label: t("send"),
        no_email: relay.participant_email.blank? ? t("no_email") : nil
      }
    }
  end

  private

  def t(key, **) = I18n.t("my_semisto.experience.messages.#{key}", **)
end
