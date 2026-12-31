# v2 : une séance d'une session Academy, à ajouter ou à modifier
# (`GET /api/v1/my/academy/sessions/:id/classes/new` et `…/seances/:seance_id`),
# pour l'écran React `/app/academy/sessions/:id/classes/…`.
#
# Les champs sont ceux du composer v1 (`schedule_entries/_form`) sur un projet
# Academy : titre, début, fin, journée entière, et la logistique (point de
# rendez-vous, hébergement, repas, à emporter, animateurs). La récurrence, le
# mode et le type de réunion, les organisateurs et les participants se règlent
# dans le composer de l'agenda (« Plus d'options », `/app/events/…`).
#
# Les dates sortent en heure locale du serveur, déjà coupées en date et heure :
# l'écran les renvoie telles quelles (`2027-03-15T09:00`), et le composer de
# l'API les relit dans le même fuseau (`Time.zone.parse`), comme les champs
# date + heure du formulaire v1.
#
# Les écritures passent par les portes existantes : `POST /recordings/:calendrier_id/schedule_entries`,
# `PATCH` et `DELETE /recordings/:id/schedule_entry`, `POST` et `DELETE /recordings/:id/cancel`.
class AcademyClassSessionResource
  include Alba::Resource

  root_key :academy_seance

  attribute(:id) { |p| p.recording&.id }
  attribute(:session_id) { |p| p.list.id }
  attribute(:projet_id) { |p| p.activity.id }
  attribute(:lecture) { |p| p.lecture }
  attribute(:calendar_id) { |p| p.calendrier&.id }

  attribute :entete do |p|
    { session: AcademySessionResource.session(p), onglets: AcademySessionResource.onglets(p, p.lecture),
      reglages: p.lecture ? nil : "/app/academy/sessions/#{p.list.id}/settings" }
  end

  attribute(:retour) { |p| "/app/academy/sessions/#{p.list.id}/overview" }

  attribute :liens do |p|
    if p.recording
      { more_options: Academio::ReactLinks.event_to_edit(p.recording.id), fiche: Academio::ReactLinks.evenement(p.recording.id) }
    else
      { more_options: Academio::ReactLinks.new_event(projet_id: p.activity.id), fiche: nil }
    end
  end

  attribute :fields do |p|
    e = p.entry
    start = e.starts_at&.in_time_zone
    finish = e.ends_at&.in_time_zone
    {
      titre: p.recording&.title.to_s,
      start_date: start&.strftime("%Y-%m-%d"),
      start_time: start&.strftime("%H:%M"),
      end_date: finish&.strftime("%Y-%m-%d"),
      end_time: finish&.strftime("%H:%M"),
      journee: e.all_day ? true : false,
      meeting_point: e.meeting_point.to_s,
      # Un texte que l'éditeur sait relire se rend en source (pièces et blocs gardés
      # compris) ; sinon il se lit assaini, sans se modifier.
      unrolled: AcademyClassSessionResource.rich_text(e.day_program),
      unrolled_editable: RichEditor.readable_back_with_attachments?(e.day_program),
      accommodation: AcademyClassSessionResource.rich_text(e.accommodation_info),
      accommodation_editable: RichEditor.readable_back_with_attachments?(e.accommodation_info),
      repas: AcademyClassSessionResource.rich_text(e.meals_info),
      meal_editable: RichEditor.readable_back_with_attachments?(e.meals_info),
      to_take: e.packing_list.join("\n"),
      animateurs: e.facilitator_ids.map(&:to_i)
    }
  end

  # La place de la séance dans une série : `series` ouvre le choix de la portée
  # (« Appliquer la modification à »), `rule` dit qu'il s'agit de la règle
  # elle-même, qu'on n'annule pas (v1 `_cancel_gesture`).
  attribute(:series) { |p| p.entry.recurring? ? true : false }
  attribute(:rule) { |p| p.entry.series? ? true : false }

  attribute :cancellation do |p|
    e = p.entry
    next nil if p.recording.nil?

    {
      annulee: e.cancelled? ? true : false,
      motif: e.cancellation_reason.presence,
      possible: !p.lecture && !e.series? && !e.cancelled? && !e.meeting_running? && !e.meeting_ended?,
      retablir: !p.lecture && e.cancelled? ? true : false
    }
  end

  attribute :offerable_facilitators do |p|
    next [] if p.lecture

    Contact.offerable_facilitators(p.activity.hub, p.entry.facilitator_ids).map { |c| { id: c.id, nom: c.display_name } }
  end

  def self.rich_text(rich)
    RichEditor.readable_back_with_attachments?(rich) ? RichBodyWithAttachments.source_html(rich) : RichHtml.assaini(rich)
  end
end
