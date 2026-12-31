# v2 : les fils relais de Semisto Experience vus par la coordination, comme
# les écrans v1 `Academio::ExperienceConversationsController#index` et `#show` :
# la liste des fils (`GET /api/v1/my/academy/experience/messages`), le plus
# récent d'abord, « À répondre » quand le dernier mot est celui de l'inscrit,
# et un fil (`…/messages/:id`) avec la réponse à la place du formateur
# (`POST …/messages/:id/reponses`).
module AcademyExperienceMessagesResource
  ROOT = "/app/academy/experience/messages".freeze

  ThreadsView = Struct.new(:lignes)
  ThreadView = Struct.new(:relais, :messages)

  def self.entete(relay)
    { id: relay.id, inscrit: relay.participant_name, session: relay.project.name, formateur: relay.trainer&.name }
  end

  class ThreadsResource
    include Alba::Resource
    include AcademyExperienceSettingsResource::Panes

    root_key :academy_experience_messages

    attribute :fils do |p|
      p.lignes.map do |l|
        last = l[:dernier]
        AcademyExperienceMessagesResource.entete(l[:relais]).merge(
          extrait: last.body.to_s.squish.truncate(140),
          a_repondre: last.to_trainer?,
          messages: l[:nombre],
          messages_libelle: I18n.t("my_semisto.experience.registrants.messages", count: l[:nombre]),
          dernier_le: last.created_at.iso8601,
          url: "#{ROOT}/#{l[:relais].id}"
        )
      end
    end
  end

  class ThreadResource
    include Alba::Resource
    include AcademyExperienceSettingsResource::Panes

    root_key :academy_experience_fil

    attribute(:fil) { |p| AcademyExperienceMessagesResource.entete(p.relais) }

    def coordination(name)
      return I18n.t("my_semisto.experience.messages.from_coordination") if name.blank?

      I18n.t("academio.experience.conversations.by_coordination", name: name)
    end

    attribute :messages do |p|
      registered = p.relais.participant_name
      trainer = p.relais.trainer&.name
      p.messages.map do |m|
        de = if m.to_trainer? then registered
        # Sans nom d'auteur, « Coordination Semisto » (la v1 écrit un tiret, que la v2 n'emploie pas).
        elsif m.by_coordination? then coordination(m.author&.display_name)
        else trainer.to_s
        end
        {
          id: m.id, sens: m.direction, de: de, coordination: m.by_coordination?, objet: m.subject.presence, corps: m.body.to_s,
          pieces_jointes: m.attachments_count.positive? ? I18n.t("my_semisto.experience.messages.attachments", count: m.attachments_count) : nil,
          le: m.created_at.iso8601
        }
      end
    end

    # Répondre : seulement un fil ouvert, vers un inscrit qui a une adresse.
    attribute :reponse do |p|
      r = p.relais
      refusal = if r.participant_email.blank? then I18n.t("my_semisto.experience.messages.no_email")
      elsif !r.open? then I18n.t("academio.experience.conversations.closed")
      end
      { possible: refusal.nil?, refus: refusal }
    end

    attribute(:liens) { |_| { fils: ROOT } }
  end
end
