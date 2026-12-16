# Weekly Academy du 2026-12-16 (Michael) : « une notification à chaque nouvelle
# inscription », pour que l'équipe Academy le voie sans aller fouiller les
# listes. Une ligne dans « Pour toi » (kind `registration`, bloc « Du nouveau »)
# et le push du navigateur ou de l'app installée, aux mêmes conditions que
# toute notification (`Recording#notify!` : sourdine, heures calmes, « Chut… »,
# réglage « Quoi »).
#
# QUI : l'équipe Academy du hub, c'est-à-dire les personnes qui ont la lentille
# Academy (`InterfaceGrant` academio), MAIS seulement celles qui peuvent ouvrir
# la session (`Project.accessible_to`). Les sessions sont fermées au reste du hub
# (décision du 2026-10-05) : une notification ne doit jamais nommer une
# inscription à quelqu'un qui ne pourrait pas l'ouvrir.
#
# Pas d'acteur : c'est la personne inscrite qui a agi, depuis le formulaire
# public, et elle n'a pas de compte. La phrase se suffit donc à elle-même
# (« Nouvelle inscription : « Marie Dupont » »).
module Academio
  class NewRegistrationAlert
    KIND = "registration".freeze

    def self.call(recording) = new(recording).call

    def initialize(recording)
      @recording = recording
    end

    def call
      return [] unless notifiable?

      @recording.notify!(kind: KIND, actor: nil, recipients: recipients, push: push)
      recipients
    end

    def recipients
      @recipients ||= begin
        hub = session.hub
        granted = User.where(kind: "human")
                      .where(id: InterfaceGrant.for_interface("academio").where(hub_id: hub.id).select(:user_id))
                      .where(id: Membership.where(hub_id: hub.id).select(:user_id))
        granted.to_a.select { |user| Project.accessible_to(user, hub).exists?(session.id) }
      end
    end

    private

    def participant = @recording.recordable
    def session = @recording.bucket

    def notifiable?
      @recording.recordable_type == "Participant" && session.is_a?(Project) && session.academy? &&
        @recording.status == "active" && participant.status != "cancelled"
    end

    # « Nouvelle inscription · Marie Dupont (+1) · Focus forêt comestible 2027 ».
    # Le clic mène à la session (la porte `/ouvrir` pose le bon hub).
    def push
      companions = participant.pack_companions.count
      name = participant.contact&.display_name.presence || @recording.title
      name = "#{name} (+#{companions})" if companions.positive?
      body = [ I18n.t("notifications.push.registration"), name, session.name ].compact_blank.join(" · ")
      { body: body, path: "/ouvrir/recording/#{@recording.id}" }
    end
  end
end
