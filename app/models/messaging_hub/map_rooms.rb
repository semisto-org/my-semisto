class MessagingHub
  # « Projets de design » in the Messagerie: the discussions of the maps of the
  # hub's team in Terranova, as its API gives them to this member. Read and
  # written live, never stored. `side`: "team", or "client" for the exchange with
  # the people the project is for, who read it too.
  class MapRooms
    # Why there is nothing to show, for the screen to say it.
    STATES = {
      "unknown_member" => "unknown_member", "several_members" => "several_members",
      "invalid_key" => "unreachable", "unreachable" => "unreachable"
    }.freeze

    def initialize(hub:, user:, side: "team")
      @link = hub.terranova_link
      @user = user
      @side = side
    end

    def list
      return { state: "off", rooms: [] } unless @link

      data = @link.discussions.rooms(@user.proven_emails)
      { state: "ready", team: @link.team_name, rooms: data.fetch("rooms").map { |room| room_json(room) } }
    rescue Terranova::Error => e
      { state: STATES.fetch(e.code, "unreachable"), team: @link.team_name, rooms: [], email_unproven: @user.email_unproven? }
    end

    def messages(map_id, before: nil)
      data = discussions.messages(map_id, @user.proven_emails, before: before)
      me = data.dig("member", "id")
      {
        map: data.fetch("map").slice("id", "name", "open", "files", "url"),
        people: Array(data["people"]).map { |person| person.slice("name", "handle").merge("agent" => person["agent"] == true) },
        guests: data["guests"]&.map { |guest| { id: guest["id"], name: guest["name"], emails: guest["emails"] == true, last_read_at: guest["lastReadAt"] } },
        level: data["level"], last_read_at: data["lastReadAt"], older: data["older"],
        messages: data.fetch("messages").map { |message| message_json(message, map_id, me) }
      }
    end

    def level!(map_id, level) = discussions.level!(map_id, level, @user.proven_emails)

    def read!(map_id) = discussions.read!(map_id, @user.proven_emails)

    def file(map_id, message_id, kind) = discussions.file(map_id, message_id, kind, @user.proven_emails)

    def write(map_id, message) = shown(map_id, discussions.write(map_id, message, @user.proven_emails))
    def edit(map_id, message_id, body) = shown(map_id, discussions.edit(map_id, message_id, body, @user.proven_emails))
    def delete(map_id, message_id) = discussions.delete(map_id, message_id, @user.proven_emails)
    def applaud(map_id, message_id, on) = shown(map_id, discussions.applaud(map_id, message_id, on, @user.proven_emails))

    private

    def shown(map_id, data) = message_json(data.fetch("message"), map_id, data.dig("member", "id"))

    def discussions = (@link || raise(Terranova::Error.new("not_found"))).discussions(side: @side)

    def room_json(room)
      client = room["client"]
      {
        id: room["id"], name: room["name"], address: room["address"], outline: room["boundary"], **side_json(room),
        client: client && { people: Array(client["people"]), **side_json(client) }
      }
    end

    def side_json(side)
      last = side["last"]
      {
        open: side["open"], unread: side["unread"].to_i, mentions: side["mentions"].to_i, url: side["url"],
        last: last && { author: last["author"], mine: last["mine"], excerpt: last["body"], at: last["at"] }
      }
    end

    def message_json(message, map_id, me)
      author = message["author"] || {}
      {
        id: message["id"], parent_id: message["parentId"], deleted: message["deleted"] == true, body: message["body"],
        author: { id: author["id"], name: author["name"] }, mine: author["id"].present? && author["id"] == me,
        client: message["client"] == true, by_email: message["byEmail"] == true,
        can_edit: message["canEdit"] == true, can_delete: message["canDelete"] == true, created_at: message["createdAt"], edited: message["editedAt"].present?,
        mentions: Array(message["mentions"]).filter_map { |mention| mention["handle"] },
        elements: Array(message["features"]).map { |f| { id: f["id"], name: f["name"], url: "#{Terranova.base_url}/maps/#{map_id}?feature=#{f["id"]}" } },
        location: message["location"], applause: applause(message["applause"]),
        voice: message["voice"]&.slice("seconds", "peaks"),
        photo: message["photo"]&.slice("caption", "video"),
        document: message["document"] && { title: message["document"]["title"], kind: message["document"]["kind"], byte_size: message["document"]["byteSize"] },
        to_check_on_site: message["fieldCheck"] && { done: message["fieldCheck"]["done"] == true }
      }
    end

    def applause(data) = data ? data.slice("count", "mine", "names") : { count: 0, mine: false, names: [] }
  end
end
