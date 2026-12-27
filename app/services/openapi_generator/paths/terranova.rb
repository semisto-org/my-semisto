class OpenapiGenerator
  module Paths
    # The hub's team in Semisto Terranova, and the discussions of its maps.
    module Terranova
      ADMIN = "Hub ADMINS only (403 forbidden), scope `projecto`.".freeze
      SCREEN = "A gesture of the screen: a Bearer token gets 403 screen_only, an impersonated session 403 impersonation_refused.".freeze
      LINK = "link: null, or {team (its name over there), state (active; refused: the key no longer opens it; unreachable: Terranova does not answer), connected_by, connected_at}".freeze
      READER = "Read live from Semisto Terranova, which decides what the caller may see, as the member of the hub's team who has one of their proven addresses. " \
               "Not in an impersonated session (403 impersonation_refused). Requires projecto.".freeze
      REFUSED = "404 not_found, 403 unknown_member or several_members (their addresses name nobody of the team, or two people), 503 terranova_unreachable.".freeze

      def self.id(name) = { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } }

      def self.paths = settings.merge(maps)

      def self.settings
        {
          "/my/hub/settings/terranova" => { "get" => {
            "summary" => "The hub's team in Semisto Terranova, for the settings screen: hub_terranova {hub, navigation, #{LINK}}. Never its key. #{ADMIN}"
          } },
          "/hub_settings/terranova_link" => {
            "post" => { "summary" => "Link the hub to its team with the key Terranova gave, tried first; replaces the previous one. Body: {key}. Returns {hub_terranova {#{LINK}}}. " \
                                     "422 key_required, invalid_key, terranova_unreachable. #{SCREEN} #{ADMIN}" },
            "delete" => { "summary" => "Forget the key: the map discussions leave the Messagerie, nothing changes in Terranova. 204. #{SCREEN} #{ADMIN}" }
          }
        }
      end

      def self.maps
        {
          "/my/messaging/maps" => { "get" => {
            "summary" => "« Projets de design » of the Messagerie: map_rooms {state (ready; off: no team linked to the hub; unknown_member, several_members; unreachable), team, " \
                         "email_unproven (the caller's main address waits for a sign-in code), rooms [{id (of the map), name, address, open, outline (GeoJSON or null), unread, mentions, " \
                         "last (null, or {author, mine, excerpt, at}), url}]}, the last spoken in first. Always 200. #{READER}"
          } },
          "/my/messaging/maps/{id}/messages" => { "get" => {
            "summary" => "One map's team discussion: {map {id, name, open (false: read only), url}, last_read_at, older, messages [{id, parent_id (the message it answers, one level), deleted, " \
                         "body (plain text with light Markdown: **bold**, *italic*, ~~struck~~, `code`, lists, > quotes), author {id, name}, mine, created_at, edited, mentions [handle, after « @ » in the body], " \
                         "elements [{id, name (after « # » in the body), url}], location ([lng, lat] or null), applause {count, mine, names}, voice (null, or {seconds, peaks}), photo (null, or {caption, video}), " \
                         "document (null, or {title, kind, byte_size}), to_check_on_site (null, or {done})}]}: 60 messages with their answers, oldest first. Marks nothing as read. #{REFUSED} #{READER}",
            "parameters" => [ id("id"), { "name" => "before", "in" => "query", "required" => false, "description" => "the id of the oldest message shown: the ones before it",
                                          "schema" => { "type" => "integer" } } ]
          } },
          "/my/messaging/maps/{id}/read" => { "post" => {
            "summary" => "The discussion was read, in both apps. 204. #{REFUSED} #{READER}", "parameters" => [ id("id") ]
          } },
          "/my/messaging/maps/{id}/messages/{message_id}/{kind}" => { "get" => {
            "summary" => "{url}: a link to the voice note, the photo or the document of a message, good for an hour without signing in. #{REFUSED} #{READER}",
            "parameters" => [ id("id"), id("message_id"), { "name" => "kind", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => %w[voice photo document] } } ]
          } }
        }
      end
    end
  end
end
