# v2 : l'onglet « Aperçu » d'une session (`GET /api/v1/my/academy/sessions/:id/overview`),
# lu comme l'écran v1 `ParticipantLists::OverviewsController#show` :
#   • ce qui partira tout seul (les e-mails automatiques et leur date) ;
#   • la note du coordinateur ;
#   • les séances, annulées comprises (barrées), en ordre chronologique ;
#   • la fiche : nom, dates, type, lieu, places, inscriptions, statut,
#     formateur·rices, chaque ligne modifiable sur place.
#
# Les écritures passent par les portes existantes : `PATCH /projects/:id`
# (nom, dates) et `PATCH /projects/:id/training` (le reste). Une séance s'ajoute
# et se modifie dans l'écran v2 `/app/academy/sessions/:id/classes/…` ; qui ne
# fait que lire l'ouvre dans le Calendrier du projet (v1).
#
# `reading` : la personne ne fait que LIRE la session ; ni « Modifier », ni
# « Ajouter une séance », ni listes de choix, comme la v1.
class AcademySessionPreviewResource
  include Alba::Resource


  root_key :academy_session_preview

  attribute(:id) { |p| p.list.id }
  attribute(:project_id) { |p| p.activity.id }
  attribute(:reading) { |p| p.reading }

  attribute :header do |p|
    { session: AcademySessionResource.session(p), tabs: AcademySessionResource.tabs(p, p.reading),
      settings: p.reading ? nil : "/app/academy/sessions/#{p.list.id}/settings" }
  end

  attribute :emails_auto do |p|
    {
      planned: p.header.upcoming_emails.map do |e|
        { kind: e.kind.to_s, label: I18n.t("academio.session.auto_emails.kinds.#{e.kind}"), date: e.date.iso8601 }
      end,
      url: "/app/academy/sessions/#{p.list.id}/emails"
    }
  end

  # The overview of 2026-12-30: what is left for the current step, the two gauges
  # and the price. Whoever only reads the session has nothing left to do in it.
  attribute(:remaining) { |p| p.reading ? [] : remaining(p).items }
  attribute(:other_tasks) { |p| p.reading ? 0 : remaining(p).other_tasks }

  attribute :seats do |p|
    capacity = p.header.capacity
    { taken: p.header.seats.taken, capacity: capacity, free: capacity && [ capacity - p.header.seats.occupied, 0 ].max }
  end

  attribute(:money) { |p| { paid_cents: p.header.paid_cents, expected_cents: p.header.expected_cents } }

  attribute :price do |p|
    base = p.list.children.where(recordable_type: "ParticipantCategory").active.order(:created_at).first&.recordable
    base && { cents: base.price_cents, deposit_cents: base.deposit_cents.to_i.positive? ? base.deposit_cents : nil }
  end

  def remaining(page) = @remaining ||= Academio::SessionRemaining.new(page.header, class_sessions: page.class_sessions)

  attribute(:note) { |p| p.activity.coordinator_note.to_s }

  attribute :class_sessions do |p|
    p.class_sessions.map do |rec|
      s = rec.recordable
      {
        id: rec.id,
        title: rec.title,
        location: s.location.presence,
        meeting_point: s.meeting_point.presence,
        canceled: s.cancelled? ? true : false,
        logistics: !s.cancelled? && s.logistics? ? true : false,
        start: s.starts_at.iso8601,
        finish: s.ends_at&.iso8601,
        all_day: s.all_day ? true : false,
        url: p.reading ? Academio::ReactLinks.event(rec.id) : Academio::ReactLinks.class_session(p.list.id, rec.id)
      }
    end
  end

  attribute(:add_class_session) { |p| p.calendar && !p.reading ? Academio::ReactLinks.new_class_session(p.list.id) : nil }

  attribute :record_sheet do |p|
    a = p.activity
    type = a.training_type
    {
      name: a.name,
      from: a.starts_on&.iso8601,
      until: a.ends_on&.iso8601,
      type: type && { id: type.id, name: type.name, color: type.color.presence },
      location: a.training_location && { id: a.training_location.id, name: a.training_location.name },
      places: a.max_participants.to_i,
      mode: a.registration_mode.to_s,
      mode_label: I18n.t("academio.registration_mode.#{a.registration_mode}", default: a.registration_mode.to_s),
      status: a.academy_status.to_s,
      status_label: I18n.t("academio.status.#{a.academy_status}", default: a.academy_status.to_s),
      trainers: p.header.facilitators.map { |c| { id: c.id, name: c.display_name } }
    }
  end

  # Les listes des champs à choix, comme dans les Réglages de la formation (v1
  # `load_referentials`). Rien pour qui ne fait que lire.
  attribute :form do |p|
    next nil if p.reading

    hub = p.activity.hub
    {
      types: hub.training_types.order(:name).map { |t| { id: t.id, name: t.name } },
      locations: hub.training_locations.order(:name).map { |l| { id: l.id, name: l.name } },
      statuses: Project::ACADEMY_STATUSES.map { |s| { key: s, label: I18n.t("academio.status.#{s}", default: s.humanize) } },
      modes: Project::REGISTRATION_MODES.map { |m| { key: m, label: I18n.t("academio.registration_mode.#{m}", default: m.humanize) } },
      offerable_trainers: Contact.offerable_facilitators(hub, p.activity.facilitator_ids).map { |c| { id: c.id, name: c.display_name } }
    }
  end
end
