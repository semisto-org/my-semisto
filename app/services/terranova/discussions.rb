module Terranova
  # The discussions of a team's maps, read for one member at a time. `emails`
  # are the addresses that member proved are theirs (`User#proven_emails`).
  class Discussions
    # After a failure, nobody waits for Terranova again during this time.
    PAUSE = 20.seconds
    PAUSED = "terranova/unreachable".freeze
    REFUSALS = %w[unknown_member several_members].freeze

    def initialize(key)
      @key = key
    end

    def team = get("/api/hub/team").fetch("team")
    def rooms(emails) = get("/api/hub/rooms", emails)

    def messages(map_id, emails, before: nil)
      get("/api/hub/maps/#{Integer(map_id)}/messages#{"?before=#{Integer(before)}" if before}", emails)
    end

    # Read in both apps at once.
    def read!(map_id, emails) = request(:post, "/api/hub/maps/#{Integer(map_id)}/read", emails)

    # A link to one file of a message, good for an hour.
    def file(map_id, message_id, kind, emails)
      get("/api/hub/maps/#{Integer(map_id)}/messages/#{Integer(message_id)}/#{kind}", emails).fetch("url")
    end

    private

    def get(path, emails = nil) = request(:get, path, emails)

    def request(verb, path, emails)
      raise Error.new("invalid_key") if @key.blank?
      raise Error.new("unknown_member") if emails && emails.empty?
      raise Error.new("unreachable") if Rails.cache.exist?(PAUSED)

      status, body = Terranova.http.public_send(verb, path, headers(emails))
      return body if status.between?(200, 299)

      raise Error.new(refusal(status, body))
    rescue Error => e
      Rails.cache.write(PAUSED, true, expires_in: PAUSE) if e.code == "unreachable"
      raise
    end

    def headers(emails)
      { "authorization" => "Bearer #{@key}", "x-member-emails" => emails&.join(", ") }.compact
    end

    def refusal(status, body)
      case status
      when 401 then "invalid_key"
      when 403 then REFUSALS.include?(body["code"]) ? body["code"] : "unreachable"
      when 404 then "not_found"
      else "unreachable"
      end
    end
  end
end
