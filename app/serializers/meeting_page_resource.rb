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
      ecrit = project&.writable_by?(viewer) ? true : false
      organise = reunion && ecrit && entry.actionable_by?(viewer) ? true : false
      # Notes et tâches : ouvertes à quiconque ÉCRIT au projet (D2, #1204), sauf
      # sur un événement annulé où l'éditeur et l'ajout disparaissent (ISC-1041).
      tient = ecrit && !entry.cancelled?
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
        can_write: tient,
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
        # Les personnes à qui confier une tâche : les humains du hub (`assign!`).
        people: tient ? entry.designatable_people.map { |u| { id: u.id, name: u.display_name } } : [],
        meeting_notes: entry.meeting_notes.includes(:user, :rich_text_body).select(&:content?).map { |n| note(n, viewer) },
        my_note: (ma_note(entry, viewer) if tient),
        actions: entry.meeting_actions.includes(:owner, :created_by, todo_recording: %i[recordable bucket parent]).map { |a| action(a, viewer) },
        task_targets: (cibles(viewer, project.hub) if tient),
        minutes: (compte_rendu(entry) if reunion && entry.meeting_ended? && entry.minutes?),
        # Les gestes du compte rendu, une fois la réunion terminée (v1
        # `minutes/_section`) : l'écrire ou le retoucher (quiconque écrit au
        # projet), le demander à Nova (`minutes_requestable_by?`), re-prévenir les
        # participants (organisateurs, sur un compte rendu de Nova). Les gardes
        # restent au modèle ; ceci n'est que l'affordance.
        minutes_gestures: (gestes_compte_rendu(entry, viewer) if reunion && ecrit && entry.meeting_ended?),
        # La ligne sous le titre (v1 `show`) : « Ajouté par », masqué pendant la
        # réunion, la récurrence, et l'heure de fin d'une réunion terminée.
        creator: (recording.creator&.display_name unless entry.meeting_running?),
        recurrence_label: (entry.recurrence_label if entry.recurring?),
        ended_times: (HELPERS.meeting_ended_times(entry) if reunion && entry.meeting_ended?),
        # Les liens utiles du type, lus en mode réunion seulement (ISC-1257).
        type_links: reunion && entry.meeting_type ? entry.meeting_type.links.map { |l| Api::V1::MeetingTypeLinksController.serialize(l) } : [],
        # « La dernière fois » : le même calcul que l'écran (`MeetingRecap`),
        # borné à ce que CE lecteur voit. La reprise s'offre à qui écrit au projet.
        last_time: derniere_fois(entry, viewer, tient),
        # Le transcript en lecture (v1 `transcripts/_stream`) : son état, ses
        # voix ; les répliques se lisent par `GET /recordings/:id/transcript`.
        transcript: (transcript(entry, recording) if reunion && !entry.cancelled? && (entry.meeting_ended? || entry.meeting_transcript)),
        # Le fil hérité de la spine (v1 `shared/comment_thread`), ouvert même sur
        # une réunion annulée (c'est là qu'on discute du report), fermé à qui ne
        # fait que lire le projet et sur un fil clos. Les séparateurs « Pendant /
        # Après la réunion » se dérivent des horodatages, comme en v1.
        # Chaque commentaire porte ce que lit son ••• (v1 `shared/_comment_menu`).
        comments: commentaires(recording, viewer, ecrit),
        comments_closed: recording.comments_closed?,
        can_comment: ecrit && !recording.comments_closed?,
        thread_separators: HELPERS.meeting_thread_separators(entry).map { |sep| { label: sep[:label], at: sep[:at].iso8601(3) } },
        # La barre de boost (v1 `shared/boost_bar`) : lisible par tous, posée et
        # retirée par qui écrit au projet (`Boost` garde la frontière).
        boosts: recording.boosts.includes(:booster).map { |b| { id: b.id, content: b.content, author: b.booster&.display_name, mine: b.booster_id == viewer&.id } },
        can_boost: ecrit,
        # Les propositions de points (v1 `agenda_proposals/_section`), en mode
        # réunion : rendues s'il y en a ou si ce lecteur peut proposer.
        proposals: (propositions(entry, viewer) if reunion),
        # Le bloc d'abonnés sous le fil (v1 `shared/_subscription_block`).
        subscription: abonnement(recording, viewer, ecrit)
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

    def note(n, viewer)
      { id: n.id, author: n.user.display_name, mine: n.user_id == viewer&.id, html: n.body.to_s, updated_label: horodatage(n.updated_at) }
    end

    # MA note, à réécrire dans l'éditeur : son HTML de travail (le client
    # l'assainit avant de l'afficher), même vide.
    def ma_note(entry, viewer)
      n = entry.meeting_notes.find_by(user_id: viewer.id)
      n && { id: n.id, html: travail(n.body), updated_label: horodatage(n.updated_at) }
    end

    # Où ranger une tâche : les mêmes offres que la modale v1, bornées à ce
    # lecteur (la garde reste au modèle). `projects` pour l'ajout,
    # `lists` (« Projet · Liste ») pour ranger, `list_projects` pour y créer
    # une liste neuve.
    def cibles(viewer, hub)
      {
        projects: MeetingAction.target_projects(viewer, hub).map { |p| { id: p.id, name: p.name } },
        lists: MeetingAction.promotion_targets(viewer, hub).map { |label, id| { id: id, label: label } },
        list_projects: MeetingAction.promotion_projects(viewer, hub).map { |p| { id: p.id, name: p.name } }
      }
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
        assignee_ids: a.assignee_ids,
        added_by: a.created_by&.display_name,
        state: a.state.to_s,
        carried: a.carried_from_id.present?,
        todo: todo && { location: a.todo_location, list_id: todo.parent_id, url: (ouvrable ? "/app/projets/#{todo.bucket_id}/todos/#{todo.id}" : nil) },
        # ISC-1058 : un fait, pas un refus. L'assigné ne pourra pas ouvrir la tâche.
        no_access: (sans_acces(a, todo) if todo)
      }
    end

    def sans_acces(action, todo)
      qui = action.todo_assignee
      qui && I18n.t("meeting_actions.assigne_sans_acces", who: qui.display_name.split(" ").first, project: todo.bucket&.name)
    end

    def gestes_compte_rendu(entry, viewer)
      {
        # Le HTML de travail, pour préremplir l'éditeur (le client l'assainit).
        source: entry.minutes? ? travail(entry.minutes) : "",
        by_hand: entry.minutes_written_by_hand?,
        can_request: entry.minutes_requestable_by?(viewer),
        can_share: entry.actionable_by?(viewer) && entry.nova_minutes?
      }
    end

    def compte_rendu(entry)
      {
        html: entry.minutes.to_s,
        by_nova: entry.nova_minutes?,
        retouched: entry.nova_minutes_retouched?,
        template: entry.nova_minutes_template.presence,
        edited_by: entry.minutes_edited_by&.display_name,
        # La signature datée de la v1 (`minutes/_stream`) : « le 4 septembre à
        # 17 h 32 · gabarit … » pour Nova, « Retouché par … le … à … » ou
        # « Écrit par … le … à … » pour la dernière main humaine.
        edited_at: entry.minutes_edited_at&.iso8601,
        nova_stamp: (HELPERS.minutes_stamp(entry) if entry.nova_minutes_at && (entry.nova_minutes? || entry.nova_minutes_retouched?)),
        edit_stamp: signature_humaine(entry)
      }
    end

    def signature_humaine(entry)
      return nil unless entry.minutes_edited_at

      if entry.nova_minutes_retouched? then HELPERS.minutes_edit_stamp(entry, "retouche")
      elsif !entry.nova_minutes? then HELPERS.minutes_edit_stamp(entry, "ecrit_par")
      end
    end

    # Le HTML de TRAVAIL d'un texte riche, pour préremplir un éditeur : le
    # contenu sans sa mise en page, passé au même assainisseur qu'ActionText
    # (balises et attributs permis, pièces jointes `action-text-attachment`
    # gardées pour l'aller-retour). Jamais le corps brut : il peut porter
    # `<script>`, un `onerror` ou un lien `javascript:` venu d'un autre client.
    def travail(texte)
      contenu = texte&.body
      contenu ? HELPERS.sanitize_action_text_content(contenu).to_s : ""
    end

    def propositions(entry, viewer)
      organise = entry.organized_by?(viewer)
      cible = (entry.postpone_target(viewer) if organise)
      {
        items: entry.agenda_proposals.ordered.includes(:author, :postponed_from).map do |p|
          {
            id: p.id,
            title: p.title,
            description: p.description,
            author: p.author&.display_name,
            mine: p.author_id == viewer&.id,
            postponed_from: (I18n.t("agenda_proposals.reporte_de", date: I18n.l(p.postponed_from.starts_at.to_date, format: :long)) if p.postponed_from&.starts_at)
          }
        end,
        can_propose: entry.proposable_by?(viewer),
        closed_notice: (if entry.cancelled? then I18n.t("agenda_proposals.annulee")
                        elsif entry.proposals_closed? then I18n.t("agenda_proposals.closes")
                        end),
        # Les gestes d'organisateur : ajouter à l'ordre du jour (pas sur une
        # réunion annulée), reporter, supprimer. La garde reste au modèle.
        can_decide: organise,
        can_accept: organise && entry.agenda_editable_by?(viewer),
        postpone_to: (cible && I18n.t("agenda_proposals.report_vers", title: cible.recording.title, date: I18n.l(cible.starts_at.to_date, format: :long))),
        postpone_unavailable: (report_impossible(entry) if organise && cible.nil?),
        title_max: AgendaProposal::TITLE_MAX,
        description_max: AgendaProposal::DESCRIPTION_MAX
      }
    end

    def report_impossible(entry)
      return I18n.t("agenda_proposals.report_sans_type") unless entry.meeting_type

      I18n.t("agenda_proposals.report_impossible", type: entry.meeting_type.name)
    end

    def commentaires(recording, viewer, ecrit)
      liste = recording.comments.includes(:creator, :recordable).to_a
      menu = CommentMenuFields.new(liste, viewer: viewer, writable: ecrit)
      liste.map { |c| commentaire(c).merge(menu.for(c)) }
    end

    # Qui sera prévenu, et les deux gestes de v1 : « Ne pas me notifier / Me
    # notifier » sur sa propre souscription, et « Ajouter/retirer des
    # personnes… » parmi qui peut voir la réunion (`mentionable_users`, la même
    # pièce fermée que l'API applique). Les candidats ne partent qu'à qui écrit
    # au projet : un lecteur n'abonne personne. Nova, l'utilisateur IA, n'est
    # jamais proposé : il ne lit aucune notification.
    def abonnement(recording, viewer, ecrit)
      abonnes = recording.subscriptions.includes(:user).order(:created_at).filter_map(&:user)
      projet = recording.bucket
      candidats = ecrit && projet.respond_to?(:mentionable_users) ? projet.mentionable_users.par_nom.to_a.reject(&:ai?) : []
      {
        sentence: I18n.t(HELPERS.subscription_sentence_key(recording), count: abonnes.size),
        subscribers: abonnes.map { |u| { id: u.id, name: u.display_name } },
        subscribed: abonnes.include?(viewer),
        can_subscribe: ecrit,
        candidates: candidats.map { |u| { id: u.id, name: u.display_name, subscribed: abonnes.include?(u) } }
      }
    end

    def commentaire(c)
      corps = c.recordable
      {
        id: c.id,
        author: c.creator&.display_name,
        created_at: c.created_at.iso8601(3),
        created_label: horodatage(c.created_at),
        body_html: (corps.body.to_s if corps.respond_to?(:body) && corps.body.present?),
        voice_note: corps.respond_to?(:voice_note) && corps.voice_note.attached?
      }
    end

    def derniere_fois(entry, viewer, reprend)
      recap = MeetingRecap.for(entry: entry, viewer: viewer)
      return nil unless recap

      precedente = recap.previous
      {
        previous: { id: recap.previous_recording.id, label: HELPERS.meeting_neighbor_label(precedente, :next), url: "/app/meetings/#{recap.previous_recording.id}" },
        summary_paragraphs: recap.summary_paragraphs,
        minutes: recap.minutes?,
        total: recap.total,
        tallies_title: (I18n.t("meeting_recap.par_personne", quand: I18n.l(precedente.starts_at.to_date, format: "%B %Y")) if recap.total.positive?),
        tallies: recap.tallies.map { |t| bilan(recap, t) },
        outstanding: recap.outstanding_actions.map { |a| { id: a.id, body: a.body, owner: a.owner&.display_name, carried: recap.carried?(a) } },
        can_carry: reprend
      }
    end

    def bilan(recap, t)
      {
        owner_id: t.owner&.id,
        owner: t.owner&.display_name,
        total: t.total,
        settled: t.settled,
        outstanding: t.outstanding,
        percent: t.percent,
        count_label: I18n.t("meeting_recap.faites", count: t.settled, total: t.total),
        open_label: (I18n.t("meeting_recap.ouvertes", count: t.outstanding) unless t.complete?),
        # Le détail par personne (v1 : la modale D14), chaque action et son état en un mot.
        actions: t.owner ? recap.actions_for(t.owner).map { |a| { id: a.id, body: a.body, settled: a.settled?, state_label: I18n.t("meeting_recap.etats.#{a.state}") } } : []
      }
    end

    def transcript(entry, recording)
      tr = entry.meeting_transcript
      return { present: false } unless tr

      {
        present: true,
        status: tr.status,
        status_label: HELPERS.transcript_status_label(tr),
        ready: tr.ready?,
        audio_name: (tr.audio.filename.to_s if tr.audio.attached?),
        duration_label: HELPERS.transcript_duration(tr.duration_seconds),
        voices_total: tr.voices_total,
        voices_attributed: tr.voices_attributed,
        processing_since: (HELPERS.transcript_duration(tr.processing_elapsed_seconds) if tr.processing?),
        unavailable: tr.unavailable?,
        failure: (I18n.t(tr.failure_key) if tr.failed?),
        voices_url: "/schedule_entries/#{recording.id}/transcript/voices",
        download_url: ("/schedule_entries/#{recording.id}/transcript/download" if tr.ready?)
      }
    end

    def date(t) = t && I18n.l(t.to_date, format: "%-d %B %Y")

    def horodatage(t) = I18n.l(t, format: "%-d %B %Y à %H:%M")
  end
end
