# #812 — INVITER des personnes dans un hub, puis les AFFECTER à des projets.
#
# Le geste vivait dans `HubSettings::PeopleController#create` et
# `HubSettings::InvitationAssignmentsController#create`. Il en est sorti pour que
# l'API (`POST /api/v1/hub_settings/people`, `POST /api/v1/hub_settings/
# invitation_assignments`) fasse EXACTEMENT ce que fait l'écran — même compte
# créé, même langue de naissance, même e-mail d'invitation, même période calme —
# sans une seconde écriture qui finirait par diverger. Les contrôleurs ne gardent
# que la lecture de LEURS paramètres et la façon de rendre le résultat.
class HubInvitation
  # `name` reste toléré (#1063) : l'ancienne forme à un seul champ se découpe au
  # premier espace, cf. `assign_name`.
  CHAMPS = %i[first_name last_name name email_address].freeze

  Resultat = Struct.new(:invites, :ajoutes, keyword_init: true) do
    def touches = invites + ajoutes
  end

  attr_reader :hub, :by, :role, :note

  def initialize(hub:, by:, role: nil, note: nil)
    @hub = hub
    @by = by
    @role = Membership::ROLES.include?(role.to_s) ? role.to_s : "member"
    @note = note.to_s.strip
  end

  # `lignes` : une liste de { first_name, last_name, name, email_address }. Une
  # ligne sans e-mail est ignorée. Un compte qui existe déjà (autre hub) est
  # simplement AJOUTÉ au hub, sans e-mail d'invitation : il a déjà un mot de passe.
  def inviter!(lignes)
    invites, ajoutes = [], []

    Array(lignes).each do |ligne|
      email = ligne[:email_address].to_s.strip.downcase
      next if email.blank?

      # 2026-10-21 — une adresse secondaire retrouve la personne, pas un doublon.
      user = User.find_by_any_email(email) || User.new(email_address: email)
      if user.new_record?
        assign_name(user, ligne)
        user.password = SecureRandom.hex(16) # posé plus tard via le lien d'invitation
        # 4.4 — un nouvel invité NAÎT dans la langue de son hub (default_locale,
        # éditable aux paramètres du hub) ; il la change ensuite dans /account.
        # La locale user étant toujours posée (validation), c'est ICI que le
        # default_locale du hub agit — pas dans la cascade runtime.
        user.locale = hub.default_locale if User::LOCALES.include?(hub.default_locale)
        user.save!
        # ISC-614 — période calme : pas d'email automatique à la création d'un
        # membre pendant la configuration d'avant-rentrée (levée auto le 5/09) ;
        # le « Envoyer un lien de connexion » du menu, geste délibéré, reste
        # vivant et rattrape qui en a besoin. La garde est INCHANGÉE — seul le
        # contenu du message l'est.
        InvitationMailer.invite(user, hub, by, note).deliver_later unless user.quiet_email?
        invites << user
      else
        ajoutes << user
      end
      hub.memberships.find_or_create_by!(user: user) { |m| m.role = role }
    end

    Resultat.new(invites: invites, ajoutes: ajoutes)
  end

  # Les personnes désignées par `ids`, BORNÉES AU HUB : un `user_ids` forgé ne
  # peut désigner que des gens qui sont déjà membres d'ici. Sans ça, l'étape
  # d'affectation deviendrait une porte pour glisser n'importe quel compte du
  # réseau dans les projets de ce hub.
  def self.membres(hub, ids)
    ids = Array(ids).map(&:to_i)
    return User.none if ids.empty?

    User.where(id: hub.memberships.where(user_id: ids).select(:user_id)).par_nom
  end

  # « Et maintenant, dans quels projets ? » — les projets où l'on peut mettre
  # quelqu'un : ACTIFS, du hub. Idempotent (`find_or_create_by!`). Rend les
  # projets effectivement touchés.
  def self.affecter!(hub:, users:, project_ids:)
    projects = hub.projects.active.where(id: Array(project_ids))
    projects.each do |project|
      users.each { |user| project.project_memberships.find_or_create_by!(user: user) }
    end
    projects
  end

  private

  # #1063 (ISC-966) — DEUX CHAMPS, ET UN SEUL QUI MARCHE ENCORE.
  #
  # L'écran poste `first_name` / `last_name`. Mais l'ancienne forme à un seul
  # `name` est encore postée par l'invitation depuis un projet et par des tests
  # d'API : elle continue de fonctionner et se DÉCOUPE au premier espace,
  # exactement comme la reprise de la migration. Inviter quelqu'un est un geste
  # qu'on fait vite ; y ajouter une friction pour gagner une colonne serait
  # payer le confort de la base avec le temps de celui qui invite.
  def assign_name(user, ligne)
    prenom, nom = ligne[:first_name].presence, ligne[:last_name].presence
    if prenom || nom
      user.first_name, user.last_name = prenom, nom
    else
      user.full_name = ligne[:name]
    end
  end
end
