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

      def self.paths = settings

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
