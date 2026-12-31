# v2 : l'accueil « Activités » de l'Academy (`GET /api/v1/my/academy/activities`),
# sérialisé depuis `Academio::ActivitiesHome`. Tous les liens mènent à un écran
# React (`Academio::ReactLinks`) : aucun ne renvoie à une page v1.
#
# Les libellés qui viennent de la v1 (phases du workflow, conflits, genres
# d'échéance) sortent déjà traduits : l'écran ne réinvente pas le vocabulaire.
class AcademyActivitiesResource
  include Alba::Resource

  # L'écran React de chaque onglet.
  V2 = {
    activities: "/app/academy",
    tasks: "/app/academy/tasks",
    documents: "/app/academy/documents",
    settings: "/app/academy/settings/promo-codes",
    locations: "/app/academy/directory/venues",
    ideas: "/app/academy/ideas",
    promo_codes: "/app/academy/settings/promo-codes",
    gift_vouchers: "/app/academy/gift-vouchers",
    experience: "/app/academy/experience",
    # L'Annuaire (A7) : participant·es, formateur·rices, lieux, Réseau Academy.
    contacts: "/app/academy/directory",
    participants: "/app/academy/directory",
    facilitators: "/app/academy/directory/trainers",
    venues: "/app/academy/directory/venues",
    directory: "/app/academy/directory/network",
    reporting: "/app/academy/reporting/finances",
    finances: "/app/academy/reporting/finances",
    filling: "/app/academy/reporting/occupancy",
    channels: "/app/academy/reporting/channels",
    types: "/app/academy/types"
  }.freeze

  root_key :academy_activities

  attribute(:tabs) { |_| self.class.tabs }
  attribute(:subtabs) { |_| self.class.subtabs }

  attribute :actions do |_|
    { add_activity: "/app/academy/sessions/new", add_type: "/app/academy/types/new" }
  end

  attribute(:upcoming) { |a| a.upcoming.map { |s| self.class.session(a, s) } }
  attribute(:past) { |a| a.past.map { |s| self.class.session(a, s) } }

  attribute :this_week do |a|
    runs = a.this_week
    { total: runs.size, due_dates: runs.first(8).map { |r| self.class.due_date(r) } }
  end

  attribute(:timeline) { |a| self.class.timeline(a) }

  # Les échéanciers en retard de toutes les sessions visibles, avec leurs
  # relances (Weekly Academy 2026-12-16).
  attribute :overdue_due_dates do |a|
    a.overdue_due_dates.map do |pa, delay|
      activity = pa.recording.bucket
      root = activity.training_root
      {
        id: pa.recording.id,
        name: pa.contact&.display_name.presence || pa.contact&.email.to_s,
        session: activity.name,
        color: self.class.color(activity),
        url: root ? "#{Academio::ReactLinks.session(root.id)}?collect=#{pa.recording.id}" : Academio::ReactLinks.project(activity.id),
        delay: delay
      }
    end
  end

  def self.tabs
    AcademioHelper::ACADEMIO_TABS.keys.map { |key| tab(key, I18n.t("academio.tabs.#{key}")) }
  end

  def self.subtabs(section = :activities)
    AcademioHelper::ACADEMIO_TABS.dig(section, :subs).map { |key| tab(key, I18n.t("academio.subtabs.#{key}")) }
  end

  def self.tab(key, label)
    { key: key.to_s, label: label, url: V2.fetch(key) }
  end

  def self.color(project) = project.training_type&.color.presence || ApplicationHelper::POLE_HEX[project.kind.to_s] || "#5b5781"

  # La page d'une session : sa page v2 (`/app/academy/sessions/:id`, l'outil
  # « Formation » du projet) ; sans outil Formation, la page React du projet.
  def self.session_link(project) = Academio::ReactLinks.session_or_project(project)

  def self.session(home, project)
    type = project.training_type
    {
      id: project.id,
      name: project.name,
      url: session_link(project),
      type: type && { id: type.id, name: type.name },
      color: color(project),
      from: project.academy_first_day&.iso8601,
      until: project.academy_last_day&.iso8601,
      status: project.academy_status,
      canceled: project.academy_cancelled?,
      # Distinct places, chronological. Each séance contributes its location,
      # else its meeting point, else the project's training location.
      location: session_venues(home.class_session_venues[project.id], project.training_location&.name),
      registrants: home.registrants[project.id].to_i,
      capacity: home.capacity(project),
      workflow: workflow(home.workflow[project.id])
    }
  end

  # Unique names joined with « · ». `pairs` is [[location, meeting_point], …].
  # A video URL becomes « En visio ».
  def self.session_venues(pairs, fallback)
    names = Array(pairs).filter_map { |location, meeting_point| venue_label(location, meeting_point, fallback) }.uniq
    names = [ venue_label(fallback) ].compact if names.empty?
    names.join(" · ").presence
  end

  # First non-blank candidate. A video URL becomes « En visio ».
  def self.venue_label(*candidates)
    candidates.each do |candidate|
      text = candidate.to_s.squish
      next if text.blank?

      return I18n.t("academio.saison.tooltip.online") if text.match?(%r{\Ahttps?://}i)

      return text
    end
    nil
  end

  STATES = { to_start: "a_lancer", running: "en_cours", finished: "termine" }.freeze

  def self.workflow(row)
    return nil unless row

    following = row.next_run
    {
      state: STATES.fetch(row.state),
      phase: row.phase,
      phase_label: row.phase && I18n.t("academio.workflow.phases.#{row.phase}"),
      next_one: following && { title: following.title, due_date: following.due_at&.to_date&.iso8601 },
      to_process: row.attention
    }
  end

  def self.phases = WorkflowStep::PHASES.map { |p| { key: p, label: I18n.t("academio.workflow.phases.#{p}") } }

  def self.due_date(run)
    root = run.project.training_root
    {
      id: run.id,
      title: run.title,
      kind: run.kind,
      kind_label: I18n.t("academio.workflow.kinds.#{run.kind}"),
      due_date: run.due_at&.to_date&.iso8601,
      overdue: run.overdue?,
      # Comme la v1 (`_this_week`) : un run qui n'est plus « prévu » (à relire,
      # retenu, en échec…) porte son état, c'est lui qui demande d'agir.
      status: run.display_status,
      status_label: (I18n.t("academio.workflow.session.statuses.#{run.display_status}") unless run.planned?),
      session: run.project.name,
      url: root ? Academio::ReactLinks.session_workflow(root.id) : Academio::ReactLinks.project(run.project.id)
    }
  end

  def self.timeline(home)
    f = home.timeline
    {
      start: f.start.strftime("%Y-%m"),
      finish: f.finish.iso8601,
      previous: (f.start << 3).strftime("%Y-%m"),
      following: (f.start >> 3).strftime("%Y-%m"),
      month: f.month.map(&:iso8601),
      phases: phases,
      rows: f.rows.map { |l| timeline_row(home, l) },
      holidays: f.holidays.map { |du, to, label| { from: du.iso8601, until: to.iso8601, label: label } }
    }
  end

  def self.timeline_row(home, row)
    prop = row.owner
    type = prop.is_a?(TrainingType)
    {
      name: prop.name,
      url: type ? AcademyTypesResource.page(prop.id) : session_link(prop),
      color: type ? prop.color.presence : nil,
      class_sessions: row.class_sessions.map { |rec, conflicts| class_session(home, rec, conflicts, type ? prop.color.presence : nil) }
    }
  end

  def self.class_session(home, rec, conflicts, row_color)
    entry = rec.recordable
    project = rec.bucket
    people = (entry.facilitator_ids.presence || project.facilitator_ids).filter_map { |id| home.facilitators[id] }
    {
      id: rec.id,
      session_id: project.id,
      session: project.name,
      type: project.training_type&.name,
      url: session_link(project),
      color: row_color || color(project),
      from: entry.starts_at.to_date.iso8601,
      until: (entry.ends_at || entry.starts_at).to_date.iso8601,
      start: entry.starts_at.iso8601,
      finish: entry.ends_at&.iso8601,
      all_day: entry.all_day ? true : false,
      session_from: project.starts_on&.iso8601,
      session_to: (project.ends_on || project.starts_on)&.iso8601,
      location: venue_label(entry.location, entry.meeting_point, project.training_location&.name),
      facilitators: people,
      registrants: home.timeline_registrants[project.id].to_i,
      capacity: home.capacity(project, home.timeline_quotas[project.id]),
      workflow: workflow(home.workflow_timeline[project.id]),
      conflicts: Array(conflicts).map { |c| I18n.t("academio.saison.conflict.#{c.kind}", detail: c.detail) }
    }
  end
end
