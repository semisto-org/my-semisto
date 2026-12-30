module Academio
  # Reporting › Canaux: where the visitors of the Academy pages come from, and how
  # many registrations each source brought (Michael, 2026-12-30, for sites such as
  # quefaire.be). Read from Plausible, like the funnel of one session
  # (`RegistrationFunnel`), but over all the sessions given.
  #
  # - Visitors: whoever opened a « formations » page of semisto.org, in any of its
  #   languages, or the registration form of one of the sessions. These pages are
  #   public and shared by the hubs; the forms are only those of `activities`.
  # - Registrations: the « Inscription » goal, for the sessions of `activities` only.
  # - Campaigns: the `utm_campaign` of tagged links, under their source.
  #
  # Stripe is no source: someone who comes back from the payment page after a long
  # while opens a new visit in Plausible, and the original source is lost. These
  # registrations are counted apart (`payment_return_registrations`).
  class TrafficSources
    CACHE_TTL = 15.minutes
    # Registrations have been sent to Plausible since then: visitors are read over
    # the same period, so that both columns can be compared.
    SINCE = RegistrationFunnel::FORM_TRACKED_SINCE
    COURSE_PATHS = %w[/fr/formations /en/courses /nl/opleidingen /es/formaciones /it/formazioni].freeze
    LIMIT = 200
    PAYMENT_HOST = /(\A|\.)stripe\.com\z/i
    NO_CAMPAIGN = [ "", "(not set)", "Direct / None" ].freeze

    # `activities`: the relation of academy projects the caller may read.
    def initialize(activities, today: Date.current)
      @activities = activities
      @today = today
    end

    def call
      base = { configured: Plausible.configured?, since: SINCE.iso8601, online_registrations: online_registrations,
               sources: [], payment_return_registrations: 0, error: nil }
      return base unless Plausible.configured?

      base.merge(stats)
    rescue Plausible::Error => e
      Rails.logger.warn("[plausible] traffic sources: #{e.message}")
      base.merge(error: "unavailable")
    end

    private

    def stats
      key = [ "academio/traffic_sources/v1", Digest::SHA256.hexdigest(tokens.join(",")), @today.iso8601 ]
      Rails.cache.fetch(key, expires_in: CACHE_TTL) do
        visitors = query("visitors", visited, "visit:source")
        by_campaign = query("visitors", visited, "visit:source", "visit:utm_campaign")
        goals = tokens.any? ? query("events", registered, "visit:source", "visit:utm_campaign") : {}
        payment, sources = visitors.keys.union(goals.keys.map(&:first)).partition { |name| name.match?(PAYMENT_HOST) }

        { sources: sources.map { |name| source(name, visitors, by_campaign, goals) }
                          .sort_by { |s| [ -s[:visitors], -s[:registrations], s[:name].downcase ] },
          payment_return_registrations: payment.sum { |name| registrations(goals, name) } }
      end
    end

    def source(name, visitors, by_campaign, goals)
      campaigns = by_campaign.keys.union(goals.keys).filter_map do |from, campaign|
        next if from != name || NO_CAMPAIGN.include?(campaign)

        { name: campaign, visitors: by_campaign.fetch([ from, campaign ], 0), registrations: goals.fetch([ from, campaign ], 0) }
      end
      { name: name, visitors: visitors.fetch(name, 0), registrations: registrations(goals, name),
        campaigns: campaigns.sort_by { |c| [ -c[:visitors], -c[:registrations], c[:name].downcase ] } }
    end

    def registrations(goals, name) = goals.sum { |(from, _), count| from == name ? count : 0 }

    def visited = [ [ "contains", "event:page", COURSE_PATHS + tokens ] ]

    def registered
      [ [ "is", "event:goal", [ Plausible::REGISTRATION_GOAL ] ], [ "is", "event:props:session", tokens ] ]
    end

    # → { source => n }, or { [source, campaign] => n } with two dimensions.
    def query(metric, filters, *dimensions)
      rows = Plausible.query(metrics: [ metric ], date_range: [ SINCE.iso8601, [ SINCE, @today ].max.iso8601 ],
                             filters: filters, dimensions: dimensions, order_by: [ [ metric, "desc" ] ],
                             pagination: { limit: LIMIT })
      rows.to_h do |row|
        values = row["dimensions"].map(&:to_s)
        [ dimensions.one? ? values.first : values, row["metrics"].first.to_i ]
      end
    end

    def tokens
      @tokens ||= ParticipantList.joins(:recording)
                                 .where(recordings: { bucket_id: @activities.select(:id), status: %w[active archived] })
                                 .where.not(registration_token: [ nil, "" ])
                                 .order(:registration_token).pluck(:registration_token)
    end

    # What My Semisto itself counted over the period: one per form sent (no
    # companions), cancelled since or not, as the goal was sent all the same.
    def online_registrations
      Participant.joins(:recording)
                 .where(recordings: { bucket_id: @activities.select(:id) })
                 .where(source: "form", companion_of_participant_id: nil)
                 .where(created_at: SINCE.beginning_of_day..).count
    end
  end
end
