# 2026-11-04 — Food Forest Heroes : les emails d'une mission.
#   assigned           — un admin t'a confié une mission : accepte ton
#                        engagement pour devenir Hero ;
#   envelope_to_review — des heures dépassent le temps prévu : le référent (à
#                        défaut, les admins du hub) dit ok depuis la mission.
# Étape 4, la vie d'une mission (gabarit commun `simple`) :
#   monthly_reminder   — le 25, aux Heroes d'une mission sans nouvelles du mois ;
#   renewal            — un rôle porté depuis six mois : on continue ?
#   inactivity         — au référent (à défaut, aux admins) : un Hero n'a rien
#                        pointé depuis six semaines, prends de ses nouvelles ;
#   handover           — au référent : un Hero passe le relais, avec son mot ;
#   accomplished       — à chaque Hero : la mission est accomplie, merci.
# Étape 5, les idées des membres :
#   proposal           — aux admins du hub : une nouvelle idée de mission ;
#   proposal_accepted  — à la personne : son idée devient une mission ;
#   proposal_declined  — à la personne : son idée est classée, avec un mot.
# 2026-12-01 :
#   interest           — au référent (à défaut, aux admins) : un membre dit
#                        « Ça m'intéresse », avec son petit mot.
# Étape 8 :
#   weekly             — le lundi, le fil de la semaine et le défi du mois.
# Étape 9 :
#   new_mission        — une mission s'ouvre dans un chantier qu'on suit.
class MissionMailer < ApplicationMailer
  def assigned(assignment)
    @assignment = assignment
    @mission = assignment.mission
    @url = MySemisto::Routing.missions_url("/#{@mission.id}/engagement")
    return if assignment.member.email.blank?

    mail(to: assignment.member.email, subject: t("missions.mailer.assigned.subject", title: @mission.title))
  end

  # `to:` : le contrôle nocturne dit à qui (jamais à la personne dont ce sont
  # les heures) ; sans lui, le référent, à défaut les admins du hub.
  def envelope_to_review(mission, flag_ids, to: nil)
    @mission = mission
    @flags = SemosFlag.where(id: flag_ids).includes(timesheet: { user: :member }).order(:worked_on)
    @url = MySemisto::Routing.missions_url("/#{mission.id}#heures")
    to = to.nil? ? reviewer_emails(mission) : Array(to).compact_blank
    return if to.empty? || @flags.empty?

    mail(to: to, subject: t("missions.mailer.envelope.subject", title: mission.title))
  end

  def monthly_reminder(assignment)
    simple(assignment.member.email, :monthly_reminder, assignment.mission, anchor: "nouvelles",
           first_name: first_name(assignment.member))
  end

  def renewal(assignment)
    simple(assignment.member.email, :renewal, assignment.mission, first_name: first_name(assignment.member))
  end

  def inactivity(assignment)
    simple(reviewer_emails(assignment.mission), :inactivity, assignment.mission, anchor: "equipe",
           name: assignment.member.display_name)
  end

  def handover(assignment)
    @note = assignment.handover_note
    simple(reviewer_emails(assignment.mission), :handover, assignment.mission, anchor: "equipe",
           name: assignment.member.display_name)
  end

  def accomplished(assignment)
    simple(assignment.member.email, :accomplished, assignment.mission, first_name: first_name(assignment.member))
  end

  def interest(interest)
    @note = interest.note
    simple(reviewer_emails(interest.mission), :interest, interest.mission, anchor: "equipe",
           name: interest.member.display_name)
  end

  def proposal(mission)
    simple(hub_admin_emails(mission), :proposal, mission, name: mission.created_by&.display_name.to_s)
  end

  def proposal_accepted(mission)
    @note = mission.decision_note
    simple(mission.created_by&.email, :proposal_accepted, mission, first_name: first_name(mission.created_by)) if mission.created_by
  end

  def proposal_declined(mission)
    @note = mission.decision_note
    simple(mission.created_by&.email, :proposal_declined, mission, first_name: first_name(mission.created_by)) if mission.created_by
  end

  def new_mission(mission, member)
    simple(member.email, :new_mission, mission, first_name: first_name(member),
           chantier: t("missions.categories.#{mission.category}"))
  end

  def weekly(member, on: Date.current)
    return if member.email.blank?
    @member = member
    @week = HeroesWeek.new(Mission.hub_ids_for(member), on: on)
    @url = MySemisto::Routing.missions_url("")
    mail(to: member.email, subject: t("missions.mailer.weekly.subject"))
  end

  private

  def hub_admin_emails(mission)
    User.joins(:memberships).where(memberships: { hub_id: mission.hub_id, role: "admin" })
        .where.not(email_address: [ nil, "" ]).pluck(:email_address)
  end

  def simple(to, key, mission, anchor: nil, **vars)
    to = Array(to).compact_blank
    return if to.empty?
    @mission = mission
    @key = key
    @vars = vars.merge(title: mission.title)
    @url = MySemisto::Routing.missions_url("/#{mission.id}#{"##{anchor}" if anchor}")
    mail(to: to, subject: t("missions.mailer.#{key}.subject", **@vars), template_name: "simple")
  end

  def first_name(member) = member.first_name.presence || member.display_name

  def reviewer_emails(mission)
    return [ mission.referent.email ] if mission.referent&.email.present?
    hub_admin_emails(mission)
  end
end
