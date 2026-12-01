# Parité interface ↔ API — INVITER DANS L'AVENTURE, écrit une fois.
#
# La mécanique vivait dans `Projects::PeopleController#create` (#780) ; l'API
# (`POST /api/v1/projects/{id}/people/invite`) l'appelle aussi. Un LOT de
# personnes en un geste : des personnes du hub (`user_ids`) et des adresses
# inconnues à créer (`emails`). Idempotent.
#
# Trois invariants que le passage au lot ne doit pas emporter :
#   1. le rôle ne s'applique QU'À LA CRÉATION de la Membership hub — ajouter
#      quelqu'un à un projet ne le rétrograde ni ne le promeut au hub ;
#   2. relier deux fois la même personne ne duplique rien et ne lève pas ;
#   3. l'e-mail respecte la période calme (ISC-614), par personne.
#
# La GARDE (admin du hub) n'est pas ici : chaque porte la pose, et la traduit
# dans son registre (alerte à l'écran, 403 nommé à l'API).
class ProjectInvitation
  Result = Struct.new(:added, :failed, keyword_init: true)

  def initialize(project:, hub:, inviter:, role: "member")
    @project = project
    @hub = hub
    @inviter = inviter
    @role = Membership::ROLES.include?(role.to_s) ? role.to_s : "member"
  end

  # Isolation stricte : un `user_id` forcé qui n'appartient pas au hub courant
  # n'est pas refusé par un garde ajouté après coup — il n'entre simplement
  # jamais dans le lot, parce que la requête part du hub.
  def call(user_ids:, emails:)
    invitees = @hub.users.where(id: user_ids).to_a
    failed = []
    emails.each do |email|
      user = find_or_invite(email)
      user ? invitees << user : failed << email
    end

    Result.new(added: invitees.uniq.select { |user| attach!(user) }, failed: failed)
  end

  private

  # Une adresse dont la forme ne tient pas ne doit pas emporter le lot entier :
  # elle revient `nil` et sera nommée dans le message, les autres passent.
  def find_or_invite(email)
    return nil unless email.match?(URI::MailTo::EMAIL_REGEXP)

    # 2026-10-21 — une adresse secondaire retrouve la personne, pas un doublon.
    user = User.find_by_any_email(email) || User.new(email_address: email)
    return user unless user.new_record?

    user.password = SecureRandom.hex(16) # la personne le définira via reset
    user.save!
    user
  rescue ActiveRecord::RecordInvalid
    nil
  end

  # Relie au hub puis au projet, et prévient. Rend `true` si la personne ENTRE
  # dans le projet — un ré-ajout ne renvoie pas d'e-mail et ne se compte pas.
  def attach!(user)
    @hub.memberships.find_or_create_by!(user: user) { |m| m.role = @role }
    return false if @project.project_memberships.exists?(user_id: user.id)

    @project.project_memberships.create!(user: user)
    # ISC-614 — période calme : l'invitation ne part pas vers un membre
    # pendant la configuration d'avant-rentrée (levée auto le 5/09).
    ProjectInvitationMailer.invite(user, @project, @inviter).deliver_later unless user.quiet_email?
    true
  end
end
