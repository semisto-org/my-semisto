class ProjectMembership < ApplicationRecord
  belongs_to :project
  belongs_to :user

  validates :user_id, uniqueness: { scope: :project_id }

  # C0 (v2 access model): « Admin du projet » or « Membre ». Both write the
  # project's content; only an admin (or a hub admin) changes its settings
  # (`Project#manageable_by?`). Existing rows were backfilled "admin" (what
  # every project member could do before roles existed); the column default is
  # "member" since.
  ROLES = %w[admin member].freeze
  validates :role, inclusion: { in: ROLES }

  def admin? = role == "admin"

  # A NEW membership is "member" unless whoever creates it may hand out the
  # settings: a hub admin or an admin of this project. At the project's birth
  # the creator's own row is admin, so a new project has its admin; after that
  # being the creator gives nothing (a creator demoted to « Membre » stays one,
  # leaving and joining again included). Read
  # from `Current.user` at the model, so every door gets the same rule: the
  # screen, the API, invitations, groups, starring, imports. Without it a
  # « Membre » who leaves and joins again would come back admin. A role passed
  # explicitly (`role:`, the project merge) is kept as given.
  before_validation :assign_role_from_actor, on: :create

  def role=(value)
    @role_given = true
    super
  end

  # Last-admin guard, as for the hub (`Membership#pas_le_dernier_admin`): a
  # project that has admins keeps at least one human admin. Nova does not count.
  validate :keeps_a_project_admin, on: :update, if: -> { will_save_change_to_role?(from: "admin") }

  # The actor's power over THIS project, read before the row exists.
  def self.grants_admin?(project, actor)
    return false if actor.nil? || project.nil?
    return true if Membership.exists?(user_id: actor.id, hub_id: project.hub_id, role: "admin")

    project.project_memberships.where(user_id: actor.id, role: "admin").exists?
  end

  # #803 — l'étoile, nommée une fois. Elle était lue par `where(starred: true)`
  # recopié dans quatre appelants ; le résumé quotidien en ajoutait un cinquième,
  # hors des contrôleurs cette fois.
  scope :starred, -> { where(starred: true) }

  # Parité interface ↔ API — L'ÉTOILE, posée par UNE méthode. L'écran bascule
  # (`starred: nil`), l'API pose une valeur explicite (idempotente : un script
  # rejoué ne défait pas ce qu'il vient de poser). L'étoile est une épingle
  # PERSONNELLE : la ligne d'appartenance se crée au besoin, comme à l'écran.
  def self.etoiler!(project:, user:, starred: nil)
    membership = project.project_memberships.find_or_create_by!(user: user)
    membership.update!(starred: starred.nil? ? !membership.starred : starred)
    membership
  end

  # #795 — l'appartenance aux salons SUIT l'appartenance au projet (parité
  # Basecamp). Posé au MODÈLE et non aux contrôleurs : on rejoint un projet par
  # plusieurs portes (invitation, ajout par un admin, API, import), et une règle
  # écrite dans une seule d'entre elles serait fausse dans les autres.
  #
  # La cloche reste l'arbitre individuel : se désabonner d'un salon tient, on ne
  # le ré-abonne pas à chaque sauvegarde — seule l'ARRIVÉE dans le projet abonne.
  after_create_commit :abonner_aux_salons
  after_destroy_commit :desabonner_des_salons

  # ── #1021 (ISC-860) — D'OÙ VIENT CETTE APPARTENANCE ? ───────────────────────
  #
  # `direct: true` = invitée en propre (personne par personne) : elle ne bouge
  # JAMAIS au gré des groupes. `direct: false` = apportée par un groupe lié : elle
  # disparaît le jour où plus aucun groupe lié ne la porte. Sans cette provenance,
  # sortir quelqu'un d'un groupe éjecterait une personne qui avait sa place à elle.
  scope :directes, -> { where(direct: true) }
  scope :derivees, -> { where(direct: false) }

  # Faire ENTRER quelqu'un par un groupe. Rend `true` si la personne entre
  # VRAIMENT — une membership déjà là garde son `direct` inchangé (une invitée en
  # propre reste directe même si le groupe l'apporte aussi) et ne renvoie pas
  # d'e-mail : lier un groupe de vingt personnes n'écrit pas vingt courriels à
  # des gens déjà dans le projet.
  def self.deriver!(project:, user:)
    return false if user.ai? # Nova est membre de tout projet, hors mécanique de groupe
    return false if exists?(project_id: project.id, user_id: user.id)

    # C0: a row a group brings is « Membre », whoever or whatever links (a hub
    # admin on the screen, a job with no actor): the link does not store who
    # made it, so the role cannot depend on it. Admin is given by hand.
    create!(project: project, user: user, direct: false, role: "member")
    prevenir(user, project)
    true
  end

  # …et l'inverse : retirer l'accès DÉRIVÉ que plus aucun groupe lié ne porte.
  # Appelée après la disparition de la source (lien délié, sortie de groupe) :
  # elle relit la base, donc la source qui vient de partir n'y est plus.
  def self.retirer_si_orpheline!(project:, user:)
    pm = find_by(project_id: project.id, user_id: user.id)
    return false if pm.nil? || pm.direct?
    return false if project.groupes_porteurs(user).exists?

    pm.destroy!
    true
  end

  # ISC-863 — l'arrivée par groupe suit EXACTEMENT la politique d'e-mail de
  # l'invitation individuelle (`Projects::PeopleController#attach!`), période
  # calme comprise (ISC-614). Sans acteur connu (import, console, job), on ne
  # prévient pas : le courriel dit « X t'a ajouté·e » et ne peut pas mentir.
  def self.prevenir(user, project)
    inviter = Current.user
    return false if inviter.nil? || user.quiet_email?

    ProjectInvitationMailer.invite(user, project, inviter).deliver_later
    true
  end

  # ISC-862 — les groupes liés à ce projet qui contiennent cette personne. C'est
  # la seule vérité que l'écran a besoin de nommer pour dire pourquoi un retrait
  # individuel ne suffit pas — pas de liste d'exclusions, qui serait une
  # troisième vérité à côté du direct et du dérivé.
  def groupes_porteurs = project.groupes_porteurs(user)

  # ISC-862 — et la règle est la MÊME quelle que soit la provenance : tant qu'un
  # groupe lié contient la personne, l'accès existe PAR LUI, et un retrait
  # individuel qui prétendrait le fermer mentirait. Y compris pour une membership
  # `direct: true` : elle ne se détruit que par le déliage du groupe ou par la
  # sortie du groupe.
  #
  # Posé au MODÈLE plutôt que dans les deux contrôleurs qui retirent (web et
  # API) : une garde écrite dans une seule d'entre elles serait fausse dans
  # l'autre. Les CASCADES en sont exemptées (`destroyed_by_association`) — un
  # projet purgé emporte ses appartenances, ce n'est pas un geste de retrait.
  before_destroy :refuser_le_retrait_porte_par_un_groupe

  private

  def refuser_le_retrait_porte_par_un_groupe
    return if destroyed_by_association
    return if (porteurs = groupes_porteurs.to_a).empty?

    errors.add(:base, I18n.t("errors.project_membership.carried_by_groups",
                             groups: porteurs.map(&:name).to_sentence))
    throw :abort
  end

  def salons = project.recordings.where(recordable_type: "Campfire")

  # #825 — les salons qui abonnent D'OFFICE. Un second Chat n'inclut pas tout le
  # monde (parité Basecamp) : arriver dans le projet ne doit pas y inscrire non
  # plus, sinon le réglage ne tiendrait que le jour de l'installation.
  def salons_a_abonnement_auto
    # #1025 — un hub qui a éteint le Chat n'abonne plus personne d'office : les
    # salons ont quitté les docks, une notification y mènerait à un écran que le
    # hub ne propose plus. Les abonnements DÉJÀ posés ne sont pas touchés —
    # éteindre n'efface rien, et rallumer doit tout rendre à l'identique.
    return salons.none unless Tool.hub_offers?("campfire", project.hub)

    racines = project.tools.where(kind: "campfire").select(&:auto_subscribe?).map(&:root_recording_id).compact
    salons.where(id: racines)
  end

  def abonner_aux_salons
    return if user.ai? # Nova est membre de tout projet et ne lit pas de notifications

    salons_a_abonnement_auto.each { |salon| salon.subscribe!(user) }
  end

  # Quitter le projet retire les abonnements : sans ça, une personne sortie
  # continuerait de recevoir les notifications d'un salon qu'elle ne peut plus
  # ouvrir — une notification qui mène à un 404.
  def desabonner_des_salons = Subscription.where(subscribable: salons, user_id: user_id).destroy_all

  def keeps_a_project_admin
    others = ProjectMembership.where(project_id: project_id, role: "admin").where.not(id: id)
                              .joins(:user).merge(User.where.not(kind: "ai"))
    errors.add(:role, :last_project_admin, message: I18n.t("project_memberships.last_admin")) unless others.exists?
  end

  private

  def assign_role_from_actor
    return if @role_given

    write_attribute(:role, founding_creator? || self.class.grants_admin?(project, Current.user) ? "admin" : "member")
  end

  # The project's birth: the creator's own row while no person (Nova aside) is
  # in the project yet.
  def founding_creator?
    return false if user_id.blank? || project.nil? || user_id != project.creator_id

    !project.project_memberships.joins(:user).merge(User.where.not(kind: "ai")).exists?
  end
end
