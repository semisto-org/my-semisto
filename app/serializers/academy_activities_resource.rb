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

  attribute(:onglets) { |_| self.class.onglets }
  attribute(:sous_onglets) { |_| self.class.sous_onglets }

  attribute :actions do |_|
    { ajouter_activite: "/app/academy/sessions/new", ajouter_type: "/app/academy/types/new" }
  end

  attribute(:a_venir) { |a| a.a_venir.map { |s| self.class.session(a, s) } }
  attribute(:passees) { |a| a.passees.map { |s| self.class.session(a, s) } }

  attribute :cette_semaine do |a|
    runs = a.cette_semaine
    { total: runs.size, echeances: runs.first(8).map { |r| self.class.echeance(r) } }
  end

  attribute(:frise) { |a| self.class.frise(a) }

  # Les échéanciers en retard de toutes les sessions visibles, avec leurs
  # relances (Weekly Academy 2026-12-16).
  attribute :echeances_en_retard do |a|
    a.echeances_en_retard.map do |pa, delay|
      activity = pa.recording.bucket
      root = activity.training_root
      {
        id: pa.recording.id,
        nom: pa.contact&.display_name.presence || pa.contact&.email.to_s,
        session: activity.name,
        couleur: self.class.couleur(activity),
        url: root ? "#{Academio::ReactLinks.session(root.id)}?collect=#{pa.recording.id}" : Academio::ReactLinks.projet(activity.id),
        retard: delay
      }
    end
  end

  def self.onglets
    AcademioHelper::ACADEMIO_TABS.keys.map { |key| onglet(key, I18n.t("academio.tabs.#{key}")) }
  end

  def self.sous_onglets(section = :activities)
    AcademioHelper::ACADEMIO_TABS.dig(section, :subs).map { |key| onglet(key, I18n.t("academio.subtabs.#{key}")) }
  end

  def self.onglet(key, label)
    { cle: key.to_s, libelle: label, url: V2.fetch(key) }
  end

  def self.couleur(project) = project.training_type&.color.presence || ApplicationHelper::POLE_HEX[project.kind.to_s] || "#5b5781"

  # La page d'une session : sa page v2 (`/app/academy/sessions/:id`, l'outil
  # « Formation » du projet) ; sans outil Formation, la page React du projet.
  def self.session_link(project) = Academio::ReactLinks.session_or_project(project)

  def self.session(home, project)
    type = project.training_type
    {
      id: project.id,
      nom: project.name,
      url: session_link(project),
      type: type && { id: type.id, nom: type.name },
      couleur: couleur(project),
      du: project.academy_first_day&.iso8601,
      au: project.academy_last_day&.iso8601,
      statut: project.academy_status,
      annulee: project.academy_cancelled?,
      # Distinct places, chronological. Each séance contributes its location,
      # else its meeting point, else the project's training location.
      lieu: session_venues(home.class_session_venues[project.id], project.training_location&.name),
      inscrits: home.inscrits[project.id].to_i,
      capacite: home.capacite(project),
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
      etat: STATES.fetch(row.state),
      phase: row.phase,
      phase_libelle: row.phase && I18n.t("academio.workflow.phases.#{row.phase}"),
      prochaine: following && { titre: following.title, echeance: following.due_at&.to_date&.iso8601 },
      a_traiter: row.attention
    }
  end

  def self.phases = WorkflowStep::PHASES.map { |p| { cle: p, libelle: I18n.t("academio.workflow.phases.#{p}") } }

  def self.echeance(run)
    root = run.project.training_root
    {
      id: run.id,
      titre: run.title,
      genre: run.kind,
      genre_libelle: I18n.t("academio.workflow.kinds.#{run.kind}"),
      echeance: run.due_at&.to_date&.iso8601,
      en_retard: run.overdue?,
      # Comme la v1 (`_this_week`) : un run qui n'est plus « prévu » (à relire,
      # retenu, en échec…) porte son état, c'est lui qui demande d'agir.
      statut: run.display_status,
      statut_libelle: (I18n.t("academio.workflow.session.statuses.#{run.display_status}") unless run.planned?),
      session: run.project.name,
      url: root ? Academio::ReactLinks.session_workflow(root.id) : Academio::ReactLinks.projet(run.project.id)
    }
  end

  def self.frise(home)
    f = home.frise
    {
      debut: f.debut.strftime("%Y-%m"),
      fin: f.fin.iso8601,
      precedent: (f.debut << 3).strftime("%Y-%m"),
      suivant: (f.debut >> 3).strftime("%Y-%m"),
      mois: f.mois.map(&:iso8601),
      phases: phases,
      lignes: f.lignes.map { |l| timeline_row(home, l) },
      conges: f.conges.map { |du, to, label| { du: du.iso8601, au: to.iso8601, libelle: label } }
    }
  end

  def self.timeline_row(home, row)
    prop = row.proprietaire
    type = prop.is_a?(TrainingType)
    {
      nom: prop.name,
      url: type ? AcademyTypesResource.page(prop.id) : session_link(prop),
      couleur: type ? prop.color.presence : nil,
      seances: row.seances.map { |rec, conflicts| seance(home, rec, conflicts, type ? prop.color.presence : nil) }
    }
  end

  def self.seance(home, rec, conflicts, row_color)
    entry = rec.recordable
    project = rec.bucket
    people = (entry.facilitator_ids.presence || project.facilitator_ids).filter_map { |id| home.animateurs[id] }
    {
      id: rec.id,
      session_id: project.id,
      session: project.name,
      type: project.training_type&.name,
      url: session_link(project),
      couleur: row_color || couleur(project),
      du: entry.starts_at.to_date.iso8601,
      au: (entry.ends_at || entry.starts_at).to_date.iso8601,
      debut: entry.starts_at.iso8601,
      fin: entry.ends_at&.iso8601,
      journee: entry.all_day ? true : false,
      session_du: project.starts_on&.iso8601,
      session_au: (project.ends_on || project.starts_on)&.iso8601,
      lieu: venue_label(entry.location, entry.meeting_point, project.training_location&.name),
      animateurs: people,
      inscrits: home.timeline_registrants[project.id].to_i,
      capacite: home.capacite(project, home.timeline_quotas[project.id]),
      workflow: workflow(home.workflow_timeline[project.id]),
      conflits: Array(conflicts).map { |c| I18n.t("academio.saison.conflict.#{c.kind}", detail: c.detail) }
    }
  end
end
