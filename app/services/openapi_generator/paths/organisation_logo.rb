class OpenapiGenerator
  module Paths
    # The logos of the organisations in the CRM (2026-12-30).
    module OrganisationLogo
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      LENS = "Requires contacto; 404 for a person or for another hub. Answers {logo_url} (null when there is none).".freeze

      def self.paths
        {
          "/my/contacts/{id}/logo/search" => { "post" => {
            "summary" => "Search the logo of an organisation on its website (contact.website_url, else the domain of its e-mail), now. " \
                         "422 no_website, 422 logo_not_found. Also unlocks the automatic search after a logo was chosen or removed. #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contacts/{id}/logo" => {
            "put" => {
              "summary" => "Choose the logo of an organisation: signed_id of a file sent with POST /direct_uploads (PNG, JPEG, WebP, GIF or SVG, 10 MB at most; " \
                           "422 unreadable_image, too_large). Kept as a PNG, empty margins cut off; the automatic search never replaces it. #{LENS}",
              "parameters" => [ ID ],
              "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "signed_id" => { "type" => "string" } }, "required" => [ "signed_id" ] } } } }
            },
            "delete" => {
              "summary" => "Remove the logo of an organisation; the automatic search does not put one back. #{LENS}",
              "parameters" => [ ID ]
            }
          },
          "/contacto/contacts/logos" => { "post" => {
            "summary" => "Websites and logos of many organisations at once (scope contacto), 100 items at most: items [{contact_id, website_url (saved, its logo is then " \
                         "searched there), image_url (the address of the very picture to keep, never replaced by the automatic search)}]; contact_id alone searches again. " \
                         "202 {queued, refused [{contact_id, error (not_found, invalid)}]}: the pictures arrive in the background, read logo_url on GET /contacto/contacts.",
            "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
              "items" => { "type" => "array", "maxItems" => 100, "items" => { "type" => "object", "required" => [ "contact_id" ], "properties" => {
                "contact_id" => { "type" => "integer" }, "website_url" => { "type" => "string" }, "image_url" => { "type" => "string" }
              } } }
            }, "required" => [ "items" ] } } } }
          } }
        }
      end
    end
  end
end
