class OpenapiGenerator
  module Paths
    # The Mail space (2026-12-23): the shared Google Workspace mailboxes of a hub.
    module MailSpace
      ADMIN = "Hub ADMINS only (403 forbidden), scope `projecto`.".freeze
      SCREEN = "A gesture of the screen: a Bearer token gets 403 screen_only, an impersonated session 403 impersonation_refused.".freeze
      MAILBOX = "{id, email_address, name, color (plum, lime, red, amber, blue, green), status (pending: waiting for an admin to confirm the address; " \
                "active; access_lost: Google no longer accepts the access, reconnect; disconnected), connected_by, synced_at, " \
                "import {finished, count, total} (conversations of the history already copied)}".freeze
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze

      LENS = "Mail lens of the hub (403 insufficient_scope), scope `mail`; it opens all the shared mailboxes of the hub.".freeze
      ROW = "{id, subject, snippet, status (to_handle, waiting, done), waiting_until, correspondent {name, email}, mailbox {id, name, color, email_address}, " \
            "assignee {id, name, short_name}, messages_count, has_attachments, at, unread (for the caller)}".freeze
      MESSAGE = "{id, outgoing, at, from {name, email}, to [{name, email}], cc, author (the colleague who wrote it from My Semisto), excerpt, " \
                "attachments [{id, filename, content_type, byte_size, url}], body ({html}: a whole document cleaned on the server, to be shown in a sandboxed " \
                "frame; or {text, quoted}; null when left out)}".freeze

      def self.paths = settings.merge(space)

      def self.space
        {
          "/mail" => { "get" => {
            "summary" => "The Mail space: mail {me, counts {mine, unassigned}, mailboxes [{id, name, color, email_address, status, to_handle, importing}], " \
                         "people [{id, name, short_name}] (who can be assigned)}. #{LENS}"
          } },
          "/mail/sync" => { "post" => { "summary" => "Ask Gmail what is new, at most every 15 seconds per mailbox. 202. #{LENS}" } },
          "/mail/conversations" => { "get" => {
            "summary" => "One page of conversations, newest first: {conversations [#{ROW}], next (to pass as `before`)}. #{LENS}",
            "parameters" => [
              query("view", "mine (default), unassigned, mailbox, sent (every conversation we wrote in) or search"),
              query("status", "to_handle (default), waiting or done; ignored by sent and search"),
              query("mailbox_id", "for the view mailbox"), query("q", "for the view search: the beginning of each word"), query("before", "the `next` of the previous page")
            ]
          } },
          "/mail/conversations/{id}" => {
            "get" => { "summary" => "A conversation and its emails, oldest first: {conversation #{ROW}, messages [#{MESSAGE}]}. Only the last 3 come with their body. #{LENS}",
                       "parameters" => [ ID ] },
            "patch" => { "summary" => "Assign it or change its status. Body: {assignee_id (null: nobody), status, waiting_until (a future day, for waiting)}. " \
                                      "« done » archives the thread in Gmail, leaving it puts it back in the inbox. Returns {conversation}. 422 invalid_date. #{LENS}",
                         "parameters" => [ ID ] }
          },
          "/mail/conversations/{id}/read" => {
            "put" => { "summary" => "Mark it read, for the caller only. #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Mark it unread, for the caller only. #{LENS}", "parameters" => [ ID ] }
          },
          "/mail/messages/{id}" => { "get" => { "summary" => "One email with its body: {message #{MESSAGE}}. #{LENS}", "parameters" => [ ID ] } },
          "/mail/attachments/{id}" => { "get" => {
            "summary" => "The file, fetched from Gmail; `download=1` to save it. 404 attachment_gone, 502 gmail_unavailable. #{LENS}", "parameters" => [ ID, query("download", "1") ]
          } }
        }
      end

      def self.query(name, description)
        { "name" => name, "in" => "query", "required" => false, "description" => description, "schema" => { "type" => "string" } }
      end

      def self.settings
        {
          "/my/hub/settings/mailboxes" => { "get" => {
            "summary" => "The shared mailboxes of the Mail space, for the settings screen: hub_mailboxes {hub, navigation, available (Google is set up on " \
                         "the server), colors, mailboxes [#{MAILBOX}], people [{id, name}] (who opens the Mail lens)}. #{ADMIN}"
          } },
          "/hub_settings/mailboxes/authorization" => { "post" => {
            "summary" => "Start connecting a mailbox: {url}, the address of Google's sign-in, where the screen goes. Body: {mailbox_id} to reconnect one. " \
                         "Google then sends the admin back to /mailboxes/callback. 422 google_not_configured. #{SCREEN} #{ADMIN}"
          } },
          "/hub_settings/mailboxes/{id}" => {
            "patch" => { "summary" => "Rename a mailbox or change its colour. Body: {name, color}. Returns {mailbox}. #{SCREEN} #{ADMIN}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Erase a mailbox and the emails copied here; nothing changes in Gmail. 422 still_connected: disconnect it first. " \
                                       "#{SCREEN} #{ADMIN}", "parameters" => [ ID ] }
          },
          "/hub_settings/mailboxes/{id}/confirm" => { "post" => {
            "summary" => "Confirm the address Google recognised: the whole history starts to be copied. Body: {name, color}. Returns {mailbox}. " \
                         "422 already_confirmed. #{SCREEN} #{ADMIN}", "parameters" => [ ID ]
          } },
          "/hub_settings/mailboxes/{id}/disconnect" => { "post" => {
            "summary" => "Stop following a mailbox and forget its access; the emails already copied stay readable. Returns {mailbox}. " \
                         "422 not_connected. #{SCREEN} #{ADMIN}", "parameters" => [ ID ]
          } }
        }
      end
    end
  end
end
