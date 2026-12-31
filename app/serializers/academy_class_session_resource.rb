# v2 : une séance d'une session Academy, à ajouter ou à modifier
# (`GET /api/v1/my/academy/sessions/:id/classes/new` et `…/seances/:class_session_id`),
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

  root_key :academy_class_session

  attribute(:id) { |p| p.recording&.id }
  attribute(:session_id) { |p| p.list.id }
  attribute(:project_id) { |p| p.activity.id }
  attribute(:reading) { |p| p.reading }
  attribute(:calendar_id) { |p| p.calendar&.id }

  attribute :header do |p|
    { session: AcademySessionResource.session(p), tabs: AcademySessionResource.tabs(p, p.reading),
      settings: p.reading ? nil : "/app/academy/sessions/#{p.list.id}/settings" }
  end

  attribute(:return_to) { |p| "/app/academy/sessions/#{p.list.id}/overview" }

  attribute :links do |p|
    if p.recording
      { more_options: Academio::ReactLinks.event_to_edit(p.recording.id), record_sheet: Academio::ReactLinks.event(p.recording.id) }
    else
      { more_options: Academio::ReactLinks.new_event(project_id: p.activity.id), record_sheet: nil }
    end
  end

  attribute :fields do |p|
    e = p.entry
    start = e.starts_at&.in_time_zone
    finish = e.ends_at&.in_time_zone
    {
      title: p.recording&.title.to_s,
      start_date: start&.strftime("%Y-%m-%d"),
      start_time: start&.strftime("%H:%M"),
      end_date: finish&.strftime("%Y-%m-%d"),
      end_time: finish&.strftime("%H:%M"),
      all_day: e.all_day ? true : false,
      meeting_point: e.meeting_point.to_s,
      # Un texte que l'éditeur sait relire se rend en source (pièces et blocs gardés
      # compris) ; sinon il se lit assaini, sans se modifier.
      unrolled: AcademyClassSessionResource.rich_text(e.day_program),
      unrolled_editable: RichEditor.readable_back_with_attachments?(e.day_program),
      accommodation: AcademyClassSessionResource.rich_text(e.accommodation_info),
      accommodation_editable: RichEditor.readable_back_with_attachments?(e.accommodation_info),
      meal: AcademyClassSessionResource.rich_text(e.meals_info),
      meal_editable: RichEditor.readable_back_with_attachments?(e.meals_info),
      to_take: e.packing_list.join("\n"),
      facilitators: e.facilitator_ids.map(&:to_i)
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
      canceled: e.cancelled? ? true : false,
      reason: e.cancellation_reason.presence,
      possible: !p.reading && !e.series? && !e.cancelled? && !e.meeting_running? && !e.meeting_ended?,
      restore: !p.reading && e.cancelled? ? true : false
    }
  end

  attribute :offerable_facilitators do |p|
    next [] if p.reading

    Contact.offerable_facilitators(p.activity.hub, p.entry.facilitator_ids).map { |c| { id: c.id, name: c.display_name } }
  end

  def self.rich_text(rich)
    RichEditor.readable_back_with_attachments?(rich) ? RichBodyWithAttachments.source_html(rich) : RichHtml.sanitized_html(rich)
  end
end
