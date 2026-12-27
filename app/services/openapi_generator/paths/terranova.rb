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

      WRITTEN = "Returns {message}, as the discussion gives it. Refused by Terranova: 403 closed, not_yours, cannot_join; 409 being_sent (the same key is on its way); " \
                "422 thread_gone, no_guest (client side: nobody reads there), too_large, or invalid with its message for the caller; 429 too_many.".freeze

      def self.id(name) = { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } }

      def self.paths = settings.merge(maps).merge(client_side)

      CLIENT = "« Avec le client »: the same, on the exchange with the people the project is for. THEY READ IT, by e-mail and on their own page; " \
               "404 when the caller may not see it. ".freeze

      # The second side of a map answers the same paths, under `/client`.
      def self.client_side
        maps.select { |path, _| path.start_with?("/my/messaging/maps/{id}/") }.to_h do |path, verbs|
          [ path.sub("{id}/", "{id}/client/"), verbs.transform_values { |operation| operation.merge("summary" => "#{CLIENT}#{operation["summary"]}") } ]
        end
      end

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
                         "last (null, or {author, mine, excerpt, at}), url, client (« Avec le client »: null when there is none for the caller, or {people (names), open, unread, mentions, last, url})}]}, the last spoken in first. Always 200. #{READER}"
          } },
          "/my/messaging/maps/{id}/messages" => { "get" => {
            "summary" => "One map's team discussion: {map {id, name, open (false: read only), files (the caller may join some), url}, level (how much of it reaches the caller, in both apps: all, mentions or none), people [{name, handle (to write after « @ »), agent}], last_read_at, older, guests (client side: [{id, name, emails (false: they turned them off), last_read_at}], otherwise null), messages [{id, parent_id (the message it answers, one level), deleted, " \
                         "body (plain text with light Markdown: **bold**, *italic*, ~~struck~~, `code`, lists, > quotes), author {id, name}, mine, client (written by one of them), by_email (they answered by e-mail), can_edit, can_delete, created_at, edited, mentions [handle, after « @ » in the body], " \
                         "elements [{id, name (after « # » in the body), url}], location ([lng, lat] or null), applause {count, mine, names}, voice (null, or {seconds, peaks}), photo (null, or {caption, video}), " \
                         "document (null, or {title, kind, byte_size}), to_check_on_site (null, or {done})}]}: 60 messages with their answers, oldest first. Marks nothing as read. #{REFUSED} #{READER}",
            "parameters" => [ id("id"), { "name" => "before", "in" => "query", "required" => false, "description" => "the id of the oldest message shown: the ones before it",
                                          "schema" => { "type" => "integer" } } ]
          }, "post" => {
            "summary" => "Write on a map, as the caller: in Terranova everyone reads and hears of it as if it came from there. Body: {body (plain text with the same light Markdown), " \
                         "parent_id (to answer in a thread), key (8 to 64 letters, digits, - or _: the same when the message is sent again, never written twice), " \
                         "file and voice (signed_id from /direct_uploads, 50 MB at most each; a picture or a video joins the map's photos)}. A file or a voice needs no body. 201. " \
                         "422 invalid_signed_id, upload_incomplete. #{WRITTEN} #{REFUSED} #{READER}",
            "parameters" => [ id("id") ]
          } },
          "/my/messaging/maps/{id}/messages/{message_id}" => {
            "patch" => { "summary" => "Rewrite one's own message. Body: {body}. #{WRITTEN} #{REFUSED} #{READER}", "parameters" => [ id("id"), id("message_id") ] },
            "delete" => { "summary" => "Delete a message, for everyone. 204, 403 not_yours. #{REFUSED} #{READER}", "parameters" => [ id("id"), id("message_id") ] }
          },
          "/my/messaging/maps/{id}/messages/{message_id}/applause" => {
            "post" => { "summary" => "Applaud a message, once per person. #{WRITTEN} #{REFUSED} #{READER}", "parameters" => [ id("id"), id("message_id") ] },
            "delete" => { "summary" => "Take one's applause back. #{WRITTEN} #{REFUSED} #{READER}", "parameters" => [ id("id"), id("message_id") ] }
          },
          "/my/messaging/maps/{id}/read" => { "post" => {
            "summary" => "The discussion was read, in both apps. 204. #{REFUSED} #{READER}", "parameters" => [ id("id") ]
          } },
          "/my/messaging/maps/{id}/level" => { "put" => {
            "summary" => "How much of the discussion reaches the caller, in both apps. Body: {level: all, mentions or none}. 204, 422 invalid. #{REFUSED} #{READER}", "parameters" => [ id("id") ]
          } },
          "/terranova/alerts" => { "post" => {
            "summary" => "Semisto Terranova only, signed with the digest of the hub's key (X-Terranova-Signature: t=…,v1=HMAC-SHA256 of \"t.body\", 5 minutes): a message was written on a map of the team. " \
                         "Body: {map {id, name}, side (team or client), message {id, parent_id, author, excerpt}, people [{id, email, mentioned, phone, emails}]}. Returns {taken: [ids]}, those My Semisto warns. " \
                         "401 invalid_signature. No token, no session.",
            "security" => []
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
