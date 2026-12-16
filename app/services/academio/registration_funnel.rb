module Academio
  # Weekly Academy 2026-12-16 (point 13) : le parcours d'inscription d'une
  # session, du site à l'inscription :
  #   1. les visiteurs de SA page sur semisto.org (toutes langues) ;
  #   2. les visiteurs de SON formulaire d'inscription (`…/<jeton>`, merci compris) ;
  #   3. les inscriptions, comptées dans My Semisto (exactes), dont celles faites
  #      en ligne par le formulaire ;
  # et d'où viennent les visiteurs du formulaire (la source de leur visite : un
  # moteur de recherche, Facebook, la newsletter, un lien UTM…), avec, pour
  # chaque source, les inscriptions que Plausible lui attribue (objectif
  # « Inscription » envoyé par la page de remerciement).
  #
  # Plausible compte des visiteurs uniques et ne voit pas ceux qui bloquent les
  # statistiques : les visites sont un ordre de grandeur, les inscriptions un
  # chiffre exact. Les chiffres lus sont gardés 15 minutes par session.
  class RegistrationFunnel
    CACHE_TTL = 15.minutes
    SOURCES_LIMIT = 8
    # Le jour où le formulaire d'inscription a commencé à envoyer ses visites à
    # Plausible : avant, l'étape 2 et les sources ne savent rien.
    FORM_TRACKED_SINCE = Date.new(2026, 12, 17)

    def self.call(recording, today: Date.current) = new(recording, today: today).call

    # `recording` : le recording de la liste de participants (comme l'écran).
    def initialize(recording, today: Date.current)
      @recording = recording
      @list = recording.recordable
      @today = today
    end

    def call
      base = {
        configured: Plausible.configured?,
        since: since.iso8601,
        form_tracked_since: FORM_TRACKED_SINCE.iso8601,
        registrations: registrations,
        page: nil, form: nil, sources: [], error: nil
      }
      return base unless Plausible.configured? && token

      base.merge(stats)
    rescue Plausible::Error => e
      Rails.logger.warn("[plausible] funnel #{recording.id}: #{e.message}")
      base.merge(error: "unavailable")
    end

    private

    attr_reader :recording, :list, :today

    def token = list.registration_token.presence
    def activity = recording.bucket

    # Depuis la création de la session (les visites de la page d'un type
    # d'activité d'avant cette session ne la concernent pas), jusqu'à aujourd'hui.
    def since
      [ recording.created_at.to_date, today ].min
    end

    def date_range = [ since.iso8601, today.iso8601 ]

    def stats
      Rails.cache.fetch([ "academio/registration_funnel/v1", recording.id, today.iso8601 ], expires_in: CACHE_TTL) do
        page = SemistoOrgPage.for(list)
        {
          page: page && page.to_h.merge(visitors: page.paths.any? ? visitors([ [ "is", "event:page", page.paths ] ]) : nil),
          form: { visitors: visitors(form_filter) },
          sources: sources
        }
      end
    end

    def form_filter = [ [ "contains", "event:page", [ token ] ] ]

    def visitors(filters)
      row = Plausible.query(metrics: [ "visitors" ], date_range: date_range, filters: filters).first
      row ? row["metrics"].first.to_i : 0
    end

    def sources
      rows = Plausible.query(metrics: [ "visitors" ], date_range: date_range, filters: form_filter,
                             dimensions: [ "visit:source" ], order_by: [ [ "visitors", "desc" ] ],
                             pagination: { limit: SOURCES_LIMIT })
      conversions = goal_by_source
      rows.map do |r|
        name = r["dimensions"].first.to_s
        { name: name, visitors: r["metrics"].first.to_i, registrations: conversions.fetch(name, 0) }
      end
    end

    # Tant que l'objectif « Inscription » n'existe pas dans Plausible, la
    # requête est refusée : les sources restent sans inscriptions, sans erreur.
    def goal_by_source
      rows = Plausible.query(metrics: [ "events" ], date_range: date_range, dimensions: [ "visit:source" ],
                             filters: [ [ "is", "event:goal", [ Plausible::REGISTRATION_GOAL ] ],
                                        [ "is", "event:props:session", [ token ] ] ])
      rows.to_h { |r| [ r["dimensions"].first.to_s, r["metrics"].first.to_i ] }
    rescue Plausible::Error
      {}
    end

    def registrations
      return { total: 0, online: 0 } unless activity

      enrolled = Recording.active
                          .where(recordable_type: "Participant", bucket_id: activity.id)
                          .joins("JOIN participants p ON p.id = recordings.recordable_id")
                          .where(p: { status: Academio::SeatCounts::ENROLLED_STATUSES })
      { total: enrolled.count, online: enrolled.where(p: { source: "form" }).count }
    end
  end
end
