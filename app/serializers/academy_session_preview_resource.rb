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
# `lecture` : la personne ne fait que LIRE la session ; ni « Modifier », ni
# « Ajouter une séance », ni listes de choix, comme la v1.
class AcademySessionPreviewResource
  include Alba::Resource


  root_key :academy_session_apercu

  attribute(:id) { |p| p.list.id }
  attribute(:projet_id) { |p| p.activity.id }
  attribute(:lecture) { |p| p.lecture }

  attribute :entete do |p|
    { session: AcademySessionResource.session(p), onglets: AcademySessionResource.onglets(p, p.lecture),
      reglages: p.lecture ? nil : "/app/academy/sessions/#{p.list.id}/settings" }
  end

  attribute :emails_auto do |p|
    {
      planned: p.header.upcoming_emails.map do |e|
        { genre: e.kind.to_s, libelle: I18n.t("academio.session.auto_emails.kinds.#{e.kind}"), date: e.date.iso8601 }
      end,
      url: "/app/academy/sessions/#{p.list.id}/emails"
    }
  end

  # The overview of 2026-12-30: what is left for the current step, the two gauges
  # and the price. Whoever only reads the session has nothing left to do in it.
  attribute(:remaining) { |p| p.lecture ? [] : remaining(p).items }
  attribute(:other_tasks) { |p| p.lecture ? 0 : remaining(p).other_tasks }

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
        titre: rec.title,
        lieu: s.location.presence,
        meeting_point: s.meeting_point.presence,
        annulee: s.cancelled? ? true : false,
        logistics: !s.cancelled? && s.logistics? ? true : false,
        debut: s.starts_at.iso8601,
        fin: s.ends_at&.iso8601,
        journee: s.all_day ? true : false,
        url: p.lecture ? Academio::ReactLinks.evenement(rec.id) : Academio::ReactLinks.seance(p.list.id, rec.id)
      }
    end
  end

  attribute(:add_class_session) { |p| p.calendrier && !p.lecture ? Academio::ReactLinks.new_class_session(p.list.id) : nil }

  attribute :fiche do |p|
    a = p.activity
    type = a.training_type
    {
      nom: a.name,
      du: a.starts_on&.iso8601,
      au: a.ends_on&.iso8601,
      type: type && { id: type.id, nom: type.name, couleur: type.color.presence },
      lieu: a.training_location && { id: a.training_location.id, nom: a.training_location.name },
      places: a.max_participants.to_i,
      mode: a.registration_mode.to_s,
      mode_label: I18n.t("academio.registration_mode.#{a.registration_mode}", default: a.registration_mode.to_s),
      statut: a.academy_status.to_s,
      status_label: I18n.t("academio.status.#{a.academy_status}", default: a.academy_status.to_s),
      formateurs: p.header.facilitators.map { |c| { id: c.id, nom: c.display_name } }
    }
  end

  # Les listes des champs à choix, comme dans les Réglages de la formation (v1
  # `load_referentials`). Rien pour qui ne fait que lire.
  attribute :formulaire do |p|
    next nil if p.lecture

    hub = p.activity.hub
    {
      types: hub.training_types.order(:name).map { |t| { id: t.id, nom: t.name } },
      lieux: hub.training_locations.order(:name).map { |l| { id: l.id, nom: l.name } },
      statuses: Project::ACADEMY_STATUSES.map { |s| { cle: s, libelle: I18n.t("academio.status.#{s}", default: s.humanize) } },
      modes: Project::REGISTRATION_MODES.map { |m| { cle: m, libelle: I18n.t("academio.registration_mode.#{m}", default: m.humanize) } },
      offerable_trainers: Contact.offerable_facilitators(hub, p.activity.facilitator_ids).map { |c| { id: c.id, nom: c.display_name } }
    }
  end
end
