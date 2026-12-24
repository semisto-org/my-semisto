class OpenapiGenerator
  module Paths
    # The network lists of the CRM (2026-12-24, lot 3).
    module ContactLists
      LENS = "Contacts lens of the hub (403 insufficient_scope), scope `contacto`.".freeze
      WRITE = "Refused in an impersonated session (403 impersonation_refused).".freeze
      ADMIN = "Hub admins only (403 forbidden).".freeze
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      ENTRY_ID = { "name" => "entry_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      LIST = "{id, name, description, color, skills [string] (the know-how of the list), count, url}".freeze
      ENTRY = "{id, skills, note, contact {id, name, url, person}, organisation {id, name, role}, city (the commune, never the address), " \
              "province (Belgium, from the postal code), point [lat, lng] of the commune or null, km (to the request given)}".freeze
      FIELDS = "name, description, color (lime, brown, navy, orange, slate, red, green, plum), skills [string]".freeze

      def self.query(name, description) = { "name" => name, "in" => "query", "required" => false, "description" => description, "schema" => { "type" => "string" } }

      def self.paths
        {
          "/my/contact-lists" => {
            "get" => { "summary" => "The network lists: {contact_lists {admin, colors, lists [#{LIST}]}}. A hub starts with six. #{LENS}" },
            "post" => { "summary" => "A new list. Body: {#{FIELDS}}. 201 {contact_list #{LIST}}. 422 invalid. #{ADMIN} #{WRITE} #{LENS}" }
          },
          "/my/contact-lists/{id}" => {
            "get" => {
              "summary" => "A list and its members: {contact_list {list #{LIST}, admin, provinces, rows [#{ENTRY}], request {id, title, contact, point} (with request_id), " \
                           "requests [{id, title, contact}] (the open requests)}}. With request_id, rows come nearest first. #{LENS}",
              "parameters" => [ ID, query("skill", "a know-how of the list"), query("province", "a province"), query("request_id", "an open request: distance from its contact") ]
            },
            "patch" => { "summary" => "Change it. Body: any of {#{FIELDS}}; know-how taken out leaves its members too. Returns {contact_list}. #{ADMIN} #{WRITE} #{LENS}", "parameters" => [ ID ] },
            "delete" => { "summary" => "Remove the list and its entries, never the contacts. 204. #{ADMIN} #{WRITE} #{LENS}", "parameters" => [ ID ] }
          },
          "/my/contact-lists/{id}/entries" => { "post" => {
            "summary" => "Add a contact. Body: {contact_id, skills [string] (among the list's), note}. 201 {entry #{ENTRY}}. 422 contact_missing, already_in_list, invalid. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } },
          "/my/contact-lists/{id}/entries/{entry_id}" => {
            "patch" => { "summary" => "Change skills or note. Returns {entry}. #{WRITE} #{LENS}", "parameters" => [ ID, ENTRY_ID ] },
            "delete" => { "summary" => "Take the contact out of the list. 204. #{WRITE} #{LENS}", "parameters" => [ ID, ENTRY_ID ] }
          },
          "/my/contact-requests/{id}/propose" => { "post" => {
            "summary" => "« Ajouter à la demande »: a note on the requester's card naming {contact_id}, linked to the request. Nothing is sent to anybody. 201 {proposed}. #{WRITE} #{LENS}",
            "parameters" => [ ID ]
          } }
        }
      end
    end
  end
end
