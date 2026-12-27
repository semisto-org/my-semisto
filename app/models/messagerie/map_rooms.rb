class Messagerie
  # « Projets de design » in the Messagerie: the discussions of the maps of the
  # hub's team in Terranova, as its API gives them to this member. Read live,
  # never stored.
  class MapRooms
    # Why there is nothing to show, for the screen to say it.
    STATES = {
      "unknown_member" => "unknown_member", "several_members" => "several_members",
      "invalid_key" => "unreachable", "unreachable" => "unreachable"
    }.freeze

    def initialize(hub:, user:)
      @link = hub.terranova_link
      @user = user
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
        map: data.fetch("map").slice("id", "name", "open", "url"),
        last_read_at: data["lastReadAt"], older: data["older"],
        messages: data.fetch("messages").map { |message| message_json(message, map_id, me) }
      }
    end

    def read!(map_id) = discussions.read!(map_id, @user.proven_emails)

    def file(map_id, message_id, kind) = discussions.file(map_id, message_id, kind, @user.proven_emails)

    private

    def discussions = (@link || raise(Terranova::Error.new("not_found"))).discussions

    def room_json(room)
      last = room["last"]
      {
        id: room["id"], name: room["name"], address: room["address"], open: room["open"], outline: room["boundary"],
        unread: room["unread"].to_i, mentions: room["mentions"].to_i, url: room["url"],
        last: last && { author: last["author"], mine: last["mine"], excerpt: last["body"], at: last["at"] }
      }
    end

    def message_json(message, map_id, me)
      author = message["author"] || {}
      {
        id: message["id"], parent_id: message["parentId"], deleted: message["deleted"] == true, body: message["body"],
        author: { id: author["id"], name: author["name"] }, mine: author["id"].present? && author["id"] == me,
        created_at: message["createdAt"], edited: message["editedAt"].present?,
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
