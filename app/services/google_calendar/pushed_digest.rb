module GoogleCalendar
  # The fingerprint of the last body sent to Google for one event, kept in the
  # Rails cache (Solid Cache in production). It only exists to skip a PATCH
  # that would change nothing: with `sendUpdates=all`, Google mails every guest
  # an "updated invitation" even when the body is identical.
  #
  # A cache and not a column on purpose: losing it costs one redundant PATCH,
  # never a missed update, so it does not deserve a migration.
  module PushedDigest
    TTL = 7.days

    module_function

    def same?(entry, google_event_id, body)
      Rails.cache.read(key(entry)) == fingerprint(google_event_id, body)
    end

    def store!(entry, google_event_id, body)
      Rails.cache.write(key(entry), fingerprint(google_event_id, body), expires_in: TTL)
    end

    def forget!(entry)
      Rails.cache.delete(key(entry))
    end

    def key(entry) = "google_calendar/pushed_digest/#{entry.id}"

    def fingerprint(google_event_id, body)
      Digest::SHA256.hexdigest([ google_event_id.to_s, canonical(body) ].to_json)
    end

    # Hash key order must not change the fingerprint.
    def canonical(value)
      case value
      when Hash then value.map { |k, v| [ k.to_s, canonical(v) ] }.sort_by(&:first)
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end
  end
end
