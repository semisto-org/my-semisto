# L'équipe d'une mission des Food Forest Heroes : confier la mission, retirer un
# appel, accepter l'engagement, relier un projet, dire ok à des heures au-delà
# du temps prévu, régler l'enveloppe. La règle est celle de la v1
# (`MySemisto::MissionTeamController`), écrite UNE fois : l'écran Hotwire et
# l'API de l'écran React (`Api::V1::MyMissionTeamController`) l'appellent tous
# deux, et aucun des deux ne la réécrit.
#
# `actor` est la fiche de la personne qui agit. Les gardes d'accès (qui est
# admin du hub, qui voit la mission) restent aux contrôleurs, comme en v1.
class MissionEquipe
  # `envelope` : refus nommés, que l'écran dit en phrase et l'API en code.
  ONLY_ENLARGE = :only_enlarge

  attr_reader :mission, :actor

  def initialize(mission, actor)
    @mission = mission
    @actor = actor
  end

  # Les membres d'un ou plusieurs hubs : les adhérents de l'association, et
  # ceux qui ont un compte dans le hub.
  def self.hub_members(hub_ids)
    Member.where(id: MemberEnrollment.where(hub_id: hub_ids).select(:member_id))
          .or(Member.where(id: User.joins(:memberships).where(memberships: { hub_id: hub_ids }).select(:member_id)))
          .order(:name).to_a
  end

  # Dire ok à des heures demande un compte (la validation est signée par un
  # utilisateur) : le référent, ou un admin du hub.
  def can_review_hours?(admin:) = actor.user.present? && (admin || mission.referent?(actor))

  # Confier la mission : retourne l'appel (enregistré ou non, avec ses erreurs).
  def assign(member)
    assignment = mission.assignments.new(member: member, assigned_by: actor)
    if assignment.save
      attach_to_project(member)
      MissionMailer.assigned(assignment).deliver_later
      fill_if_complete
    end
    assignment
  end

  # Un appel pas encore accepté se retire sans laisser de trace.
  def unassign(assignment_id)
    assignment = mission.assignments.pending.find_by(id: assignment_id)
    assignment&.destroy!
    assignment
  end

  # L'engagement accepté : la personne devient Hero et entre dans le projet.
  def accept_engagement
    assignment = mission.assignment_of(actor)
    return nil unless assignment
    assignment.accept! if assignment.pending?
    attach_to_project(actor)
    assignment
  end

  # Relier un projet du hub, ou le créer en un clic. Retourne le projet, ou nil.
  def link_project(project_id: nil, create: false)
    project = create ? create_project! : Project.where(hub_id: mission.hub_id).find_by(id: project_id)
    return nil unless project
    mission.update!(project: project)
    mission.assignments.live.includes(:member).each { attach_to_project(_1.member) }
    project
  end

  # Les lignes que le contrôle a retenues au nom de CETTE mission. Un signalement
  # d'avant `mission_id` (#206) la retrouve par ses heures.
  def pending_flags
    flags = SemosFlag.pending.where(kind: "mission_envelope", hub_id: mission.hub_id)
    flags.where("data->>'mission_id' = ?", mission.id.to_s)
         .or(flags.where("data->>'mission_id' IS NULL").where(timesheet_id: mission.contributions.sheets.map(&:id)))
  end

  # Dire ok à une ligne retenue. Retourne le signalement, ou nil s'il n'est pas
  # de cette mission. Le référent ne dit pas ok à ses propres heures : la règle
  # est celle de `SemosFlag#clear!`, qui lève `SemosFlag::OwnFlag` (le motif
  # est vérifié avant toute écriture).
  def clear_flag(flag_id)
    flag = pending_flags.find_by(id: flag_id)
    return nil unless flag
    flag.clear!(by: actor.user)
    flag
  end

  # Le référent agrandit le temps prévu ; un admin le règle librement.
  # Retourne true, ONLY_ENLARGE, ou false (`mission.errors` dit pourquoi).
  def set_envelope(hours, admin:)
    hours = hours.to_s.tr(",", ".").to_d
    return ONLY_ENLARGE if !admin && mission.hours_envelope && hours < mission.hours_envelope
    mission.update(hours_envelope: hours)
  end

  private

  def fill_if_complete
    mission.update!(status: "filled") if mission.open? && mission.reload.free_places.zero?
  end

  # Le Hero entre dans le projet de la mission pour y pointer ses heures :
  # un compte est créé au besoin (comme une invitation au projet).
  def attach_to_project(member)
    return unless mission.project && actor.user
    ProjectInvitation.new(project: mission.project, hub: mission.hub, inviter: actor.user)
                     .call(user_ids: [ member.user&.id ].compact, emails: member.user ? [] : [ member.email ])
  end

  def create_project!
    creator = actor.user
    return nil unless creator
    project = mission.hub.projects.create!(name: mission.title.first(100), kind: "circle", access: "invite_only", creator: creator)
    project.project_memberships.find_or_create_by!(user: creator)
    (Project.default_tools(mission.hub) - project.tools.pluck(:kind)).each { |kind| project.install_tool!(kind: kind, creator: creator) }
    project
  end
end
