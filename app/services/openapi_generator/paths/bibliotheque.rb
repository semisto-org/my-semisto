class OpenapiGenerator
  module Paths
    # v2 : la Bibliothèque du collectif, hors projet (MyBibliothequeController).
    # Décrite ici pour qu'un agent (MCP `list_operations library`) trouve tout
    # ce que l'écran fait : dossiers, fichiers, documents, liens, corbeille.
    module Bibliotheque
      ID = [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ].freeze
      COMMON = " The hub's Library (« Bibliothèque », outside any project), in the hub of X-Hub-Id. Active members only " \
               "(403 bibliotheque_forbidden otherwise, or on a folder restricted to groups I am not in). Scope projecto.".freeze
      WRITE = " Writing needs write access to the folder (403 bibliotheque_forbidden for a reader).".freeze
      ITEM = "item {id, title, type (vault|upload|document|cloud_link), created_at, updated_at, creator {id, name}; " \
             "a vault adds color, restricted, contents}".freeze
      IDS = { "type" => "array", "items" => { "type" => "integer" }, "description" => "Recording ids of library items (folders, files, documents, links)" }.freeze

      def self.body(required: [], **properties)
        schema = { "type" => "object", "properties" => properties.transform_keys(&:to_s) }
        schema["required"] = required.map(&:to_s) if required.any?
        { "required" => true, "content" => { "application/json" => { "schema" => schema } } }
      end

      def self.query(name, type = "integer", description = nil)
        param = { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => type } }
        param["description"] = description if description
        param
      end

      def self.paths
        {
          "/my/library" => { "get" => {
            "summary" => "The root folder of the Library: bibliotheque {id, title, root: true, writable, groups, inherited_restriction, breadcrumb, archive, " \
                         "items [#{ITEM}]}. Use its id as parent_id / folder_id to write at the root." + COMMON
          } },
          "/my/library/folders" => {
            "get" => { "summary" => "Every folder I can see, flat in tree order (root first, each folder followed by its children): " \
                                    "folders [{id, title, path (names of the folders above), root, restricted, parent_id, files_count}]. The list to pick a destination from (move, upload, create)." + COMMON },
            "post" => { "summary" => "Create a folder. Body {title, parent_id (a folder id; the root when absent), color (optional, Vault::COLORS)}. " \
                                     "201 {dossier: item}." + WRITE + COMMON,
                        "requestBody" => body(required: %i[title],
                                              title: { "type" => "string" },
                                              parent_id: { "type" => "integer", "description" => "Parent folder; the root when absent" },
                                              color: { "type" => "string", "enum" => Vault::COLORS }) }
          },
          "/my/library/folders/{id}" => {
            "get" => { "summary" => "One folder and its contents, same shape as GET /my/library (items = its folders, files, documents and links). 404 when not a library folder I can see." + COMMON,
                       "parameters" => ID },
            "patch" => { "summary" => "Change a folder: title, color, and/or group_ids (restrict the folder to groups; [] opens it to all active members; " \
                                      "not on the root; 422 would_lock_you_out when I am in none of the groups). Groups come from GET /my/library/groups. " \
                                      "Returns bibliotheque (the folder, as GET)." + WRITE + COMMON,
                         "parameters" => ID,
                         "requestBody" => body(title: { "type" => "string" },
                                               color: { "type" => "string", "enum" => Vault::COLORS },
                                               group_ids: { "type" => "array", "items" => { "type" => "integer" } }) }
          },
          "/my/library/folders/{id}/archive" => { "post" => {
            "summary" => "« Télécharger » a selection of the folder as a zip (VaultZipJob). Body {ids} (children of the folder; all when empty). " \
                         "Restricted subfolders never enter the zip. 202 {count, archive: {state: preparing}}; GET the folder later, its archive becomes " \
                         "{state: ready, url}. 422 empty_selection." + COMMON,
            "parameters" => ID, "requestBody" => body(ids: IDS)
          } },
          "/my/library/uploads" => { "post" => {
            "summary" => "Add files to a folder. First reserve each file with POST /direct_uploads (purpose project_upload for files over the default cap, " \
                         "or none) and PUT its bytes with the returned curl; then send the signed ids here. Body {parent_id, signed_ids (1 to 50)}. " \
                         "201 {uploads: [item], failures: [{signed_id, code}]} (codes invalid_signed_id | upload_incomplete | invalid); " \
                         "422 files_required | too_many_files | no_file_added." + WRITE + COMMON,
            "requestBody" => body(required: %i[signed_ids],
                                  parent_id: { "type" => "integer", "description" => "Destination folder; the root when absent" },
                                  signed_ids: { "type" => "array", "items" => { "type" => "string" }, "description" => "signed_id of each POST /direct_uploads" })
          } },
          "/my/library/uploads/{id}" => { "get" => {
            "summary" => "One file: upload {id, title, caption, file {filename, content_type, byte_size, checksum, download_url, expires_at, preview_url, thumbnail_url}, " \
                         "versions [{id, filename, created_at, author, byte_size, download_url}], " \
                         "pdf_conversion {available (a .docx), state (pending | failed | null)}, writable, parent_id, breadcrumb}. " + FILE_DOWNLOAD_NOTE + COMMON,
            "parameters" => ID
          } },
          "/my/library/uploads/{id}/version" => { "post" => {
            "summary" => "« Nouvelle version » of a file: the previous file stays in its versions. Body {signed_id (POST /direct_uploads, purpose project_upload), " \
                         "rename (true to take the new file's name)}. 201 {upload}. 422 invalid_signed_id | upload_incomplete | too_large." + WRITE + COMMON,
            "parameters" => ID,
            "requestBody" => body(required: %i[signed_id], signed_id: { "type" => "string" }, rename: { "type" => "boolean" })
          } },
          "/my/library/uploads/{id}/convert_to_pdf" => { "post" => {
            "summary" => "« Convertir en PDF » a Word file (.docx): the PDF takes its place and its name, the .docx stays in the versions. In the background: " \
                         "202 {upload} with pdf_conversion.state pending; GET the file until it is null (done) or failed (the .docx is untouched). " \
                         "Asking again while pending changes nothing. 422 not_convertible." + WRITE + COMMON,
            "parameters" => ID
          } },
          "/my/library/documents" => { "post" => {
            "summary" => "Write a document (rich text) in a folder. Body {parent_id, title, body (HTML)}. 201 {document: {id}}. 422 title_required." + WRITE + COMMON,
            "requestBody" => body(required: %i[title],
                                  parent_id: { "type" => "integer", "description" => "Folder; the root when absent" },
                                  title: { "type" => "string" }, body: { "type" => "string", "description" => "HTML" })
          } },
          "/my/library/documents/{id}" => {
            "get" => { "summary" => "One document: document {id, title, body_html, updated_at, writable, parent_id, breadcrumb, attachments}." + COMMON, "parameters" => ID },
            "patch" => { "summary" => "Revise a document (a new revision): title and/or body (HTML). Returns document. 422 title_required." + WRITE + COMMON,
                         "parameters" => ID,
                         "requestBody" => body(title: { "type" => "string" }, body: { "type" => "string", "description" => "HTML" }) }
          },
          "/my/library/cloud_links" => { "post" => {
            "summary" => "Add a link (Google Drive, Dropbox, any URL) to a folder. Body {parent_id, url, title, service, notes (HTML)}. " \
                         "201 {cloud_link: item}. 422 url_required | url_invalid." + WRITE + COMMON,
            "requestBody" => body(required: %i[url],
                                  parent_id: { "type" => "integer", "description" => "Folder; the root when absent" },
                                  url: { "type" => "string" }, title: { "type" => "string" },
                                  service: { "type" => "string", "description" => "Detected from the URL when absent" },
                                  notes: { "type" => "string", "description" => "HTML" })
          } },
          "/my/library/cloud_links/{id}" => { "get" => {
            "summary" => "One link: cloud_link {id, title, url, service, notes_html, writable, parent_id, breadcrumb}." + COMMON, "parameters" => ID
          } },
          "/my/library/import" => { "post" => {
            "summary" => "« Ranger dans la Bibliothèque »: move a project's folder, file, document or link (recording_id, one I can open) into a library folder (parent_id). " \
                         "It leaves the project. Returns item. 422 import_refused; 403 read_only_project." + WRITE + COMMON,
            "requestBody" => body(required: %i[recording_id parent_id], recording_id: { "type" => "integer" }, parent_id: { "type" => "integer" })
          } },
          "/my/library/search" => { "get" => {
            "summary" => "Search by name in a folder and its subfolders (the root when folder_id is absent): items [item + folder {id, title, path}]." + COMMON,
            "parameters" => [ query("q", "string"), query("folder_id") ]
          } },
          "/my/library/groups" => { "get" => {
            "summary" => "The hub's groups, to restrict a folder (PATCH /my/library/folders/{id} group_ids): groups [{id, name, members_count, member (true when I am in it)}]." + COMMON
          } },
          "/my/library/items/{id}" => { "patch" => {
            "summary" => "Rename a folder, file, document or link. Body {title}. Returns item. 422 root_untouchable." + WRITE + COMMON,
            "parameters" => ID, "requestBody" => body(required: %i[title], title: { "type" => "string" })
          } },
          "/my/library/move" => { "post" => {
            "summary" => "Move a selection into another folder. Body {ids, folder_id}. Returns moved [item], failures [{id, code already_there | into_itself | invalid}], folder {id, title}." + WRITE + COMMON,
            "requestBody" => body(required: %i[ids folder_id], ids: IDS, folder_id: { "type" => "integer" })
          } },
          "/my/library/trash" => {
            "get" => { "summary" => "The Library's trash: items [item + trashed_at, folder {id, title, path}]. Purged automatically after 30 days." + COMMON },
            "post" => { "summary" => "Put a selection in the trash (a folder takes its contents with it, and brings them back). Body {ids}. Returns trashed [ids]. " \
                                     "Restorable with POST /my/library/restore." + COMMON,
                        "requestBody" => body(required: %i[ids], ids: IDS) }
          },
          "/my/library/restore" => { "post" => {
            "summary" => "Take items out of the trash. Body {ids}. Returns restored [item]." + COMMON,
            "requestBody" => body(required: %i[ids], ids: IDS)
          } },
          "/my/library/purge" => { "post" => {
            "summary" => "Delete for good items already in the trash (irreversible: ask the person first). Body {ids} or {all: true} to empty the trash. Returns purged [ids]." + COMMON,
            "requestBody" => body(ids: IDS, all: { "type" => "boolean" })
          } }
        }
      end
    end
  end
end
