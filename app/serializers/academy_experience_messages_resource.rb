# v2 : les fils relais de Semisto Experience vus par la coordination, comme
# les écrans v1 `Academio::ExperienceConversationsController#index` et `#show` :
# la liste des fils (`GET /api/v1/my/academy/experience/messages`), le plus
# récent d'abord, « À répondre » quand le dernier mot est celui de l'inscrit,
# et un fil (`…/messages/:id`) avec la réponse à la place du formateur
# (`POST …/messages/:id/reponses`).
module AcademyExperienceMessagesResource
  ROOT = "/app/academy/experience/messages".freeze

  ThreadsView = Struct.new(:rows)
  ThreadView = Struct.new(:relay, :messages)

  def self.header(relay)
    { id: relay.id, registrant: relay.participant_name, session: relay.project.name, trainer: relay.trainer&.name }
  end

  class ThreadsResource
    include Alba::Resource
    include AcademyExperienceSettingsResource::Panes

    root_key :academy_experience_messages

    attribute :threads do |p|
      p.rows.map do |l|
        last = l[:latest]
        AcademyExperienceMessagesResource.header(l[:relay]).merge(
          excerpt: last.body.to_s.squish.truncate(140),
          to_answer: last.to_trainer?,
          messages: l[:number],
          messages_label: I18n.t("my_semisto.experience.registrants.messages", count: l[:number]),
          last_on: last.created_at.iso8601,
          url: "#{ROOT}/#{l[:relay].id}"
        )
      end
    end
  end

  class ThreadResource
    include Alba::Resource
    include AcademyExperienceSettingsResource::Panes

    root_key :academy_experience_thread

    attribute(:thread) { |p| AcademyExperienceMessagesResource.header(p.relay) }

    def coordination(name)
      return I18n.t("my_semisto.experience.messages.from_coordination") if name.blank?

      I18n.t("academio.experience.conversations.by_coordination", name: name)
    end

    attribute :messages do |p|
      registered = p.relay.participant_name
      trainer = p.relay.trainer&.name
      p.messages.map do |m|
        de = if m.to_trainer? then registered
        # Sans nom d'auteur, « Coordination Semisto » (la v1 écrit un tiret, que la v2 n'emploie pas).
        elsif m.by_coordination? then coordination(m.author&.display_name)
        else trainer.to_s
        end
        {
          id: m.id, direction: m.direction, de: de, coordination: m.by_coordination?, subject: m.subject.presence, body: m.body.to_s,
          attachments: m.attachments_count.positive? ? I18n.t("my_semisto.experience.messages.attachments", count: m.attachments_count) : nil,
          le: m.created_at.iso8601
        }
      end
    end

    # Répondre : seulement un fil ouvert, vers un inscrit qui a une adresse.
    attribute :reply do |p|
      r = p.relay
      refusal = if r.participant_email.blank? then I18n.t("my_semisto.experience.messages.no_email")
      elsif !r.open? then I18n.t("academio.experience.conversations.closed")
      end
      { possible: refusal.nil?, refusal: refusal }
    end

    attribute(:links) { |_| { threads: ROOT } }
  end
end
