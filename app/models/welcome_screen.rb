# ISC-918/919 (#1045) — L'INTERRUPTEUR DE L'ÉCRAN D'ACCUEIL, ET LA LISTE QUI SE VIDE.
#
# Terranova compte deux utilisateurs actifs ; les autres comptes existent déjà,
# créés à l'invitation avec un mot de passe aléatoire (`SecureRandom.hex(16)`)
# que personne ne connaît. Le canal normal — l'email d'invitation — est muet
# jusqu'au 4 septembre inclus (`User::QUIET_EMAIL_UNTIL`), justement le jour où
# l'équipe découvre l'application ensemble. D'où un écran public, le temps d'un
# onboarding.
#
# CE QUI EST LA FONCTION, C'EST L'INTERRUPTEUR, pas la page. Michael a tranché
# l'exposition (équipe restreinte qui se connaît) À LA CONDITION de pouvoir
# éteindre et rallumer à volonté. Éteint, `/welcome` rend un 404 : un écran
# désactivé ne doit pas annoncer son existence — ni page vide, ni message.
#
# Le réglage se range dans le jsonb `hubs.settings`, sur le motif déjà en place
# (`ConceptioSettings`, `WalOnMapLayers`) : AUCUNE migration pour un booléen par
# hub.
#
# Et ce qui rend le dispositif sain sans rien ajouter : LA LISTE SE VIDE TOUTE
# SEULE. Une personne qui a posé son mot de passe n'y figure plus — la fenêtre
# d'exposition se referme d'elle-même au fil de la présentation.
class WelcomeScreen
  KEY = "welcome_screen".freeze

  def self.enabled?(hub) = stored(hub)["enabled"] == true

  def self.stored(hub)
    raw = hub&.settings.is_a?(Hash) ? hub.settings[KEY] : nil
    raw.is_a?(Hash) ? raw : {}
  end

  # Écrit l'interrupteur. On `merge` plutôt qu'on remplace `settings` : le jsonb
  # est partagé avec les autres réglages du hub (politique de devis, calques
  # WalOnMap) — l'écraser les emporterait.
  def self.store!(hub, enabled)
    valeur = ActiveModel::Type::Boolean.new.cast(enabled) ? true : false
    hub.update!(settings: (hub.settings || {}).merge(KEY => { "enabled" => valeur }))
    valeur
  end

  # Les hubs qui ont allumé. Requête SQL et non un `select` en Ruby : c'est le
  # point d'entrée d'une page PUBLIQUE, elle ne doit pas charger tous les hubs
  # pour en retenir un.
  def self.enabled_hubs
    Hub.where("hubs.settings -> ? ->> 'enabled' = 'true'", KEY)
  end

  # ISC-919 — QUI N'A JAMAIS REJOINT, dans CE hub.
  #
  # Les deux signaux, et pas un seul : `last_seen_at` est posé de façon throttlée
  # (`User::SEEN_THROTTLE`) et pourrait manquer à qui vient de se connecter,
  # tandis qu'une `Session` prouve une vraie connexion et survit à la fermeture
  # de l'onglet. Humains seulement — Nova et les comptes techniques ne posent pas
  # de mot de passe. Isolation hub stricte : l'appartenance passe par les
  # memberships du hub demandé, jamais par une liste globale.
  def self.pending(hub)
    return User.none unless hub

    User.never_joined.where(kind: "human")
        .where(id: hub.memberships.select(:user_id))
        # #1063 — le tri se lit dans les colonnes VIVANTES : `users.name` est
        # gelée au jour de la migration et vaut NULL pour tout compte créé
        # ensuite, c'est-à-dire précisément ceux que cet écran liste.
        .order(Arel.sql("LOWER(COALESCE(NULLIF(#{User::NOM_COMPLET_SQL}, ''), users.email_address))"))
  end

  # La même liste, mais sur TOUS les hubs allumés : c'est elle qui autorise (ou
  # refuse) une personne à l'écran de confirmation, sans avoir à trimballer le
  # hub d'un écran à l'autre.
  def self.pending_anywhere
    User.never_joined.where(kind: "human")
        .where(id: Membership.where(hub_id: enabled_hubs.select(:id)).select(:user_id))
  end

  # Le hub d'accueil d'une personne : celui, parmi les hubs allumés, dont elle
  # est membre. Un seul aujourd'hui ; le premier par nom si un jour il y en a
  # plusieurs — le multi-hub élaboré est hors périmètre (#1045).
  def self.hub_for(user)
    return nil unless user

    enabled_hubs.where(id: Membership.where(user_id: user.id).select(:hub_id)).order(:name).first
  end
end
