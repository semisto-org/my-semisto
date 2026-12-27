module Terranova
  # The discussions of a team's maps, read and written for one member at a time. `emails`
  # are the addresses that member proved are theirs (`User#proven_emails`). A map
  # has two sides: its team's discussion, and « Avec le client » (`side: "client"`).
  class Discussions
    # After a failure, nobody waits for Terranova again during this time.
    PAUSE = 20.seconds
    PAUSED = "terranova/unreachable".freeze
    REFUSALS = %w[unknown_member several_members closed not_yours cannot_join thread_gone no_guest being_sent too_large too_many invalid].freeze

    def initialize(key, side: "team")
      @key = key
      @side = side
    end

    def team = get("/api/hub/team").fetch("team")
    def rooms(emails) = get("/api/hub/rooms", emails)

    def messages(map_id, emails, before: nil)
      get("#{map_path(map_id)}/messages#{"?before=#{Integer(before)}" if before}", emails)
    end

    # Read in both apps at once.
    def read!(map_id, emails) = request(:post, "#{map_path(map_id)}/read", emails)

    # How much of it reaches them, in both apps: all, mentions or none.
    def level!(map_id, level, emails) = request(:put, "#{map_path(map_id)}/level", emails, { level: level })

    # A link to one file of a message, good for an hour.
    def file(map_id, message_id, kind, emails)
      get("#{message_path(map_id, message_id)}/#{kind}", emails).fetch("url")
    end

    # `message`: body, parent_id, key (the same when it is sent again), file and
    # voice (blobs). Each gesture gives back the member and the message.
    def write(map_id, message, emails) = request(:post, "#{map_path(map_id)}/messages", emails, message.compact)
    def edit(map_id, message_id, body, emails) = request(:patch, message_path(map_id, message_id), emails, { body: body })
    def delete(map_id, message_id, emails) = request(:delete, message_path(map_id, message_id), emails)
    def applaud(map_id, message_id, on, emails) = request(on ? :post : :delete, "#{message_path(map_id, message_id)}/applause", emails)

    private

    def map_path(map_id) = "/api/hub/maps/#{Integer(map_id)}#{"/client" if @side == "client"}"
    def message_path(map_id, message_id) = "#{map_path(map_id)}/messages/#{Integer(message_id)}"

    def get(path, emails = nil) = request(:get, path, emails)

    def request(verb, path, emails, form = nil)
      raise Error.new("invalid_key") if @key.blank?
      raise Error.new("unknown_member") if emails && emails.empty?
      raise Error.new("unreachable") if Rails.cache.exist?(PAUSED)

      status, body = Terranova.http.call(verb, path, headers(emails), form)
      return body if status.between?(200, 299)

      raise Error.new(refusal(status, body), body["message"])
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
      when 403, 409, 422, 429 then REFUSALS.include?(body["code"]) ? body["code"] : "unreachable"
      when 404 then "not_found"
      else "unreachable"
      end
    end
  end
end
