# « En train d'écrire » (Michael, 2026-10-05), partagé par la v1
# (`MessagerieController#ecrit`) et la v2 (`Api::V1::MyMessagingController`).
#
# Rien n'est enregistré : un signal, diffusé sur le flux personnel de chacun
# de ceux que le message rendrait non lu (les abonnés du salon, les
# participants de la conversation), jamais l'auteur, jamais Nova. Une
# diffusion par personne et par lieu toutes les trois secondes au plus.
#
# La v1 l'affiche dans sa barre (HTML Turbo) ; la v2 le reçoit en JSON
# (`Messagerie::Diffusion.ecrit!`). Les deux partent ensemble : quelqu'un qui
# écrit dans la v1 s'annonce dans la v2, et l'inverse.
module Messagerie::Ecrit
  # Le magasin du `rate_limit` des routes API « écrit » : le cache de l'app
  # (Solid Cache en production), qu'un test remplace par une mémoire (le cache
  # de test est un null_store), comme `LoginCode::Throttle`.
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  module_function

  # `lieu` : "canal" (id du recording) ou "direct" (id de la conversation).
  def signaler!(auteur:, hub:, lieu:, id:, destinataires:)
    cle = [ "messagerie-ecrit", auteur.id, lieu == "canal" ? "salon" : "ping", id ].join(":")
    return unless Rails.cache.write(cle, true, expires_in: 3.seconds, unless_exist: true)

    destinataires.where.not(id: auteur.id).where(kind: "human").find_each do |destinataire|
      Turbo::StreamsChannel.broadcast_replace_to destinataire, hub, :notifications,
                                                 target: "my_bar_pings_activite",
                                                 partial: "shared/my_bar_pings_activite",
                                                 locals: { qui: auteur.display_name }
      Messagerie::Diffusion.ecrit!(destinataire, hub, lieu: lieu, id: id, auteur: auteur)
    end
  end
end
