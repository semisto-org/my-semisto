# v2 : la page d'une réunion en lecture (`GET /api/v1/my/meetings/:id`). Même
# lecture que l'écran v1 `schedule_entries#show` ; hors mode réunion, comme à
# l'écran, ni ordre du jour, ni statut, ni compte rendu. Le texte riche sort par
# `RichText#to_s` : le rendu ActionText, ASSAINI, pour tout client (jeton compris).
class MeetingPageResource
  HELPERS = ApplicationController.helpers

  class << self
    def call(recording, viewer:)
      entry = recording.recordable
      project = recording.bucket
      reunion = entry.meeting_mode?
      organise = reunion && entry.actionable_by?(viewer) && project&.writable_by?(viewer) ? true : false
      {
        id: recording.id,
        title: recording.title,
        url_v1: "/schedule_entries/#{recording.id}",
        project: project && { id: project.id, name: project.name, url: "/app/projets/#{project.id}" },
        when_label: HELPERS.schedule_entry_when(entry).presence,
        location: lieu(entry),
        video_url: (entry.meeting_url if entry.joinable?),
        notes_html: (entry.notes.to_s if entry.notes.present? && entry.notes.to_plain_text.strip.present?),
        cancelled: entry.cancelled? ? { reason: entry.cancellation_reason.presence, by: entry.cancelled_by&.display_name } : nil,
        meeting_mode: reunion,
        # Les gestes d'organisateur (démarrer, terminer, tenir l'ordre du jour) :
        # la garde du modèle (`organized_by?`) ET le droit d'écrire au projet.
        can_organize: organise,
        status: (statut(entry) if reunion),
        type: entry.meeting_type&.then { |t| { id: t.id, name: t.name, url: "/app/meetings/types/#{t.id}" } },
        previous: (voisine(entry.previous_meeting(viewer)) if reunion),
        next: (voisine(entry.next_meeting(viewer)) if reunion),
        organizers: entry.organizers.map(&:display_name),
        participants: entry.participants.map(&:display_name),
        attendees: entry.attended_users.map(&:display_name),
        agenda: reunion ? ordre_du_jour(entry) : [],
        # Le sélecteur de porteur offre ce que l'écran v1 offre : les personnes du projet.
        owner_options: organise ? project.people_candidates.map { |u| { id: u.id, name: u.display_name } } : [],
        meeting_notes: entry.meeting_notes.includes(:user, :rich_text_body).select(&:content?).map { |n| note(n) },
        actions: entry.meeting_actions.includes(:owner, todo_recording: %i[recordable bucket parent]).map { |a| action(a, viewer) },
        minutes: (compte_rendu(entry) if reunion && entry.meeting_ended? && entry.minutes?)
      }
    end

    private

    def statut(entry)
      return "running" if entry.meeting_running?
      return "ended" if entry.meeting_ended?

      "upcoming"
    end

    # Le lien visio est dérivé du lieu : il n'apparaît pas deux fois (v1 `_details`).
    def lieu(entry)
      place = entry.location.to_s
      join = entry.meeting_url
      place = place.sub(join, "").sub(/[\s·,;:|–-]+\z/, "") if join
      place.strip.presence
    end

    def voisine(autre)
      rec = autre&.recording
      return nil unless rec

      { id: rec.id, title: rec.title, date_label: date(autre.starts_at), url: "/app/meetings/#{rec.id}" }
    end

    def ordre_du_jour(entry)
      entry.agenda_items.includes(:owner, :rich_text_description, note: :rich_text_body).map do |item|
        {
          id: item.id,
          kind: item.kind,
          title: item.display_title,
          duration_minutes: item.duration_minutes,
          owner: item.owner&.display_name,
          owner_id: item.owner_id,
          state: item.state.to_s,
          description_html: (item.rich_text_description.to_s if item.description?),
          note_html: (item.note.body.to_s if item.note?)
        }
      end
    end

    def note(n)
      { id: n.id, author: n.user.display_name, html: n.body.to_s, updated_label: horodatage(n.updated_at) }
    end

    # Où vit la tâche née de l'action : nommée toujours, liée seulement si ce
    # lecteur peut ouvrir son projet.
    def action(a, viewer)
      todo = a.todo_recording
      ouvrable = todo && Project.openable_by(viewer, todo.bucket.hub).exists?(id: todo.bucket_id)
      {
        id: a.id,
        body: a.body,
        assignees: a.assignees.map(&:display_name),
        state: a.state.to_s,
        carried: a.carried_from_id.present?,
        todo: todo && { location: a.todo_location, url: (ouvrable ? "/app/projets/#{todo.bucket_id}/taches" : nil) }
      }
    end

    def compte_rendu(entry)
      {
        html: entry.minutes.to_s,
        by_nova: entry.nova_minutes?,
        template: entry.nova_minutes_template.presence,
        edited_by: entry.minutes_edited_by&.display_name
      }
    end

    def date(t) = t && I18n.l(t.to_date, format: "%-d %B %Y")

    def horodatage(t) = I18n.l(t, format: "%-d %B %Y à %H:%M")
  end
end
