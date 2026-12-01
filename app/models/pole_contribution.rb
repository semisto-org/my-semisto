# LA CONTRIBUTION D'UNE ACTIVITÉ AU POT COMMUN — ce que dit l'écran, ce que
# sert l'API, ce que fige la clôture (2026-10-07).
#
# Trois états, et un seul objet pour les dire :
#   • HORS RÈGLE — le pôle n'a pas de règle, ou l'activité a commencé avant sa
#     date d'effet, ou elle n'a pas encore de date : rien à verser (`applicable?`
#     faux). Les activités d'avant le 8 octobre 2026 restent ainsi.
#   • OUVERTE — une règle s'applique : le partage est une ESTIMATION, recalculée
#     sur le bénéfice net du bilan tant que personne n'a clôturé.
#   • CLÔTURÉE — le partage est celui de la clôture, figé. Si le bilan a bougé
#     depuis, `drift_cents` le dit ; on ne recompte pas en douce.
#
# QUELLE RÈGLE ? Celle du pôle de l'activité, en vigueur à sa PREMIÈRE SÉANCE
# (séances actives, non annulées) — à défaut, sa date de début. Une activité
# Academy sans pôle posé est rattachée au pôle Academy du hub.
#
# SEMISTO EXPERIENCE (2026-10-08) — une session Experience ne suit PAS la règle
# du pôle : rien ne va au pot commun. Son partage est celui de son décompte
# (`Experience::Statement`) : part du formateur, pot du pôle, pot d'un projet,
# selon la répartition datée (`ExperienceShareRule`) ; la clôture fige les trois.
#
# QUI ? Clôturer : un admin du hub, ou qui porte le grant `academio` ou
# `administratio` — ceux qui valident les dépenses. Rouvrir : un admin du hub.
class PoleContribution
  POLE_KEY_BY_KIND = { "academy" => "academy" }.freeze

  class NotApplicable < StandardError; end
  class AlreadyClosed < StandardError; end
  class NotClosed < StandardError; end

  attr_reader :project, :net_cents

  # Les contributions de plusieurs activités du même hub, en une passe :
  # { project_id => PoleContribution }. La lentille Academy en affiche quinze.
  def self.for_projects(hub, net_by_project)
    ids = net_by_project.keys.map(&:id)
    return {} if ids.empty?

    firsts   = first_sessions(ids)
    closings = ContributionClosing.where(project_id: ids).index_by(&:project_id)
    poles    = hub.poles.to_a
    rules    = ContributionRule.where(hub_id: hub.id).order(effective_from: :desc).to_a.group_by(&:pole_id)
    experiences = ExperienceProposal.includes(:experience_slot, experience_trainer: :contact)
                                    .where(status: "selected", project_id: ids).index_by(&:project_id)
    net_by_project.to_h do |project, net|
      statement = (p = experiences[project.id]) && Experience::Statement.new(p, closing: closings[project.id])
      [ project.id, new(project, net_cents: net, first_session_on: firsts[project.id], closing: closings[project.id],
                        poles: poles, rules: rules, statement: statement) ]
    end
  end

  def self.for(project, net_cents:) = for_projects(project.hub, { project => net_cents })[project.id]

  # { project_id => Date } de la première séance active et non annulée.
  def self.first_sessions(project_ids)
    Recording.active.without_cancelled_events
             .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("se.starts_at IS NOT NULL")
             .group(:bucket_id).minimum("se.starts_at")
             .transform_values { |t| t.in_time_zone.to_date }
  end

  def initialize(project, net_cents:, first_session_on:, closing:, poles:, rules:, statement: nil)
    @statement = statement
    @project = project
    @net_cents = net_cents.to_i
    @first_session_on = first_session_on
    @closing = closing
    @poles = poles
    @rules = rules
  end

  def closing = @closing
  def closed? = @closing.present?

  # Le décompte Experience de la session, nil pour toute autre activité.
  def statement = @statement
  def experience? = @statement.present?

  def pole
    return @closing.pole if closed?
    @pole ||= @poles.find { |p| p.id == project.pole_id } ||
              (key = POLE_KEY_BY_KIND[project.kind]) && @poles.find { |p| p.canonical_key == key }
  end

  def started_on = @first_session_on || project.starts_on

  def rule
    return nil if experience?
    return @closing.contribution_rule if closed?
    return nil unless pole && started_on
    @rule ||= Array(@rules[pole.id]).find { |r| r.effective_from <= started_on }
  end

  def applicable? = closed? || (experience? ? statement.applicable? : rule.present?)

  def rate_percent
    return 0 if experience?

    closed? ? @closing.rate_percent : rule&.rate_percent
  end
  def pole_rate_percent = rate_percent && 100 - rate_percent

  # Le bénéfice net sur lequel porte le partage : celui de la clôture, sinon
  # celui du bilan à l'instant.
  def basis_net_cents
    return statement.net_cents if experience?

    closed? ? @closing.net_cents : net_cents
  end

  def common_pot_cents
    return 0 if experience?

    closed? ? @closing.common_pot_cents : split.first
  end

  def pole_pot_cents
    return statement.pole_cents if experience?

    closed? ? @closing.pole_pot_cents : split.last
  end

  # Ce que le bilan a bougé depuis la clôture (dépense saisie après coup…).
  def drift_cents
    return statement.drift_cents if experience?

    closed? ? net_cents - @closing.net_cents : 0
  end

  def closable_by?(user, hub = project.hub)
    return false unless user && applicable? && !closed?
    hub_admin?(user, hub) || user.granted?("academio", hub: hub) || user.granted?("administratio", hub: hub)
  end

  def reopenable_by?(user, hub = project.hub) = closed? && user.present? && hub_admin?(user, hub)

  def close!(by:)
    raise AlreadyClosed if closed?
    raise NotApplicable unless applicable?
    return close_experience!(by) if experience?

    common, own = split
    @closing = ContributionClosing.create!(
      hub: project.hub, project: project, pole: pole, contribution_rule: rule, closed_by: by,
      closed_at: Time.current, rate_percent: rule.rate_percent, net_cents: net_cents,
      common_pot_cents: common, pole_pot_cents: own
    )
  rescue ActiveRecord::RecordNotUnique
    raise AlreadyClosed
  end

  def reopen!
    raise NotClosed unless closed?
    @closing.destroy!
    @closing = nil
    @statement = Experience::Statement.new(@statement.proposal, closing: nil) if experience?
  end

  # La forme servie par l'API — les mêmes chiffres que l'écran. nil hors règle.
  def to_h
    return nil unless applicable?
    return experience_h if experience?

    {
      pole: pole&.label, base: rule&.base, rate_percent: rate_percent, pole_rate_percent: pole_rate_percent,
      started_on: started_on, net_cents: basis_net_cents,
      common_pot_cents: common_pot_cents, pole_pot_cents: pole_pot_cents,
      status: closed? ? "closed" : "open",
      closed_at: @closing&.closed_at, closed_by: @closing&.closed_by&.full_name, drift_cents: drift_cents
    }
  end

  private

  def split = ContributionRule.split(net_cents, rule.rate_percent)

  def close_experience!(by)
    trainer, own, pot = statement.shares
    @closing = ContributionClosing.create!(
      hub: project.hub, project: project, pole: pole, experience_share_rule: statement.rule, closed_by: by,
      closed_at: Time.current, rate_percent: 0, net_cents: statement.net_cents,
      common_pot_cents: 0, pole_pot_cents: own, project_pot_cents: pot, pot_project: statement.pot_project,
      trainer_cents: trainer, reimbursed_expenses_cents: statement.reimbursed_cents
    )
    @statement = Experience::Statement.new(statement.proposal, closing: @closing)
    @closing
  rescue ActiveRecord::RecordNotUnique
    raise AlreadyClosed
  end

  def experience_h
    {
      pole: pole&.label, base: "experience", rate_percent: 0, pole_rate_percent: statement.rule&.pole_percent,
      started_on: started_on, net_cents: basis_net_cents, common_pot_cents: 0, pole_pot_cents: pole_pot_cents,
      status: closed? ? "closed" : "open",
      closed_at: @closing&.closed_at, closed_by: @closing&.closed_by&.full_name, drift_cents: drift_cents,
      experience: statement.to_h
    }
  end

  def hub_admin?(user, hub) = user.memberships.find_by(hub_id: hub.id)&.admin? || false
end
