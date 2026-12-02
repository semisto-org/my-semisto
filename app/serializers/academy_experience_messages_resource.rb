# v2 : les fils relais de Semisto Experience vus par la coordination, comme
# les écrans v1 `Academio::ExperienceConversationsController#index` et `#show` :
# la liste des fils (`GET /api/v1/my/academy/experience/messages`), le plus
# récent d'abord, « À répondre » quand le dernier mot est celui de l'inscrit,
# et un fil (`…/messages/:id`) avec la réponse à la place du formateur
# (`POST …/messages/:id/reponses`).
module AcademyExperienceMessagesResource
  RACINE = "/app/academy/experience/messages".freeze

  Fils = Struct.new(:lignes)
  Fil = Struct.new(:relais, :messages)

  def self.entete(relais)
    { id: relais.id, inscrit: relais.participant_name, session: relais.project.name, formateur: relais.trainer&.name }
  end

  class FilsResource
    include Alba::Resource
    include AcademyExperienceReglagesResource::Volets

    root_key :academy_experience_messages

    attribute :fils do |p|
      p.lignes.map do |l|
        dernier = l[:dernier]
        AcademyExperienceMessagesResource.entete(l[:relais]).merge(
          extrait: dernier.body.to_s.squish.truncate(140),
          a_repondre: dernier.to_trainer?,
          messages: l[:nombre],
          messages_libelle: I18n.t("my_semisto.experience.registrants.messages", count: l[:nombre]),
          dernier_le: dernier.created_at.iso8601,
          url: "#{RACINE}/#{l[:relais].id}"
        )
      end
    end
  end

  class FilResource
    include Alba::Resource
    include AcademyExperienceReglagesResource::Volets

    root_key :academy_experience_fil

    attribute(:fil) { |p| AcademyExperienceMessagesResource.entete(p.relais) }

    def coordination(nom)
      return I18n.t("my_semisto.experience.messages.from_coordination") if nom.blank?

      I18n.t("academio.experience.conversations.by_coordination", name: nom)
    end

    attribute :messages do |p|
      inscrit = p.relais.participant_name
      formateur = p.relais.trainer&.name
      p.messages.map do |m|
        de = if m.to_trainer? then inscrit
        # Sans nom d'auteur, « Coordination Semisto » (la v1 écrit un tiret, que la v2 n'emploie pas).
        elsif m.by_coordination? then coordination(m.author&.display_name)
        else formateur.to_s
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
      refus = if r.participant_email.blank? then I18n.t("my_semisto.experience.messages.no_email")
      elsif !r.open? then I18n.t("academio.experience.conversations.closed")
      end
      { possible: refus.nil?, refus: refus }
    end

    attribute(:liens) { |_| { fils: RACINE } }
  end
end
