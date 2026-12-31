module GoogleCalendar
  # LE MÉNAGE DES ORPHELINS (Michael, 2026-12-16) — les événements de l'agenda
  # `google@semisto.org` que plus aucune fiche My Semisto ne tient.
  #
  # Deux sources probables :
  #   • les DOUBLONS d'avant le correctif du 2026-11-11 : trois poussées
  #     parallèles créaient trois événements Google pour une seule fiche, qui
  #     n'en a retenu qu'un (`google_event_id`). Les deux autres ne recevaient
  #     plus aucune mise à jour, ni la suppression ;
  #   • les événements dont la fiche a été jetée sans que le jumeau Google parte
  #     (doublons du même genre, ou suppression d'avant la bascule).
  #
  # La règle, et elle est prudente exprès :
  #   keep     tout événement dont l'identifiant est celui d'une fiche, quelle
  #            qu'elle soit ;
  #   orphan   un événement ORGANISÉ par le compte, NON référencé, dont la
  #            description porte le permalien d'une fiche (`/schedule_entries/N`) :
  #            c'est l'application qui l'a créé, et la fiche N ne le tient plus ;
  #   unknown  tout le reste (sans permalien, ou invitation reçue par le compte) :
  #            on n'y touche jamais, on le montre.
  class Orphans
    PERMALINK = %r{/schedule_entries/(\d+)}

    Finding = Struct.new(:event_id, :title, :starts, :recording_id, :verdict, :reason, keyword_init: true) do
      def orphan? = verdict == :orphan
    end

    def initialize(client: Client.new, since: Time.current.beginning_of_day)
      @client = client
      @since = since
    end

    def findings
      @findings ||= begin
        events = @client.list(since: @since)
        held = ScheduleEntry.where(google_event_id: events.map { |e| e["id"] }.compact)
                            .pluck(:google_event_id).to_set
        events.map { |event| judge(event, held) }
      end
    end

    def orphans = findings.select(&:orphan?)

    # Supprime les orphelins, sans écrire aux invités (`notify: false`) sauf
    # demande. Retourne le nombre d'événements retirés.
    def delete!(notify: false)
      orphans.each { |finding| @client.delete_item!(finding.event_id, notify: notify) }.size
    end

    private

    def judge(event, held)
      id = event["id"]
      recording_id = event["description"].to_s[PERMALINK, 1]&.to_i
      finding = Finding.new(event_id: id, title: event["summary"].to_s,
                            starts: starts(event), recording_id: recording_id)

      if held.include?(id)
        finding.verdict = :keep
        finding.reason = "tenu par sa fiche"
      elsif event.dig("organizer", "self") != true
        finding.verdict = :unknown
        finding.reason = "invitation reçue, pas organisée par le compte"
      elsif recording_id.nil?
        finding.verdict = :unknown
        finding.reason = "sans lien vers My Semisto"
      else
        finding.verdict = :orphan
        finding.reason = orphan_reason(recording_id)
      end
      finding
    end

    def orphan_reason(recording_id)
      recording = Recording.find_by(id: recording_id, recordable_type: "ScheduleEntry")
      return "fiche #{recording_id} supprimée" if recording.nil?
      return "fiche #{recording_id} à la corbeille" if recording.status == "trashed"
      return "fiche #{recording_id} archivée" if recording.status == "archived"

      "doublon de la fiche #{recording_id}, qui pousse vers un autre événement"
    end

    def starts(event)
      start = event["start"] || {}
      start["dateTime"].presence || start["date"].to_s
    end
  end
end
