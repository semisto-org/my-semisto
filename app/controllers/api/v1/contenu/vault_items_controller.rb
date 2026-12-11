module Api
  module V1
    module Contenu
      # Docs & Fichiers par jeton, au geste près de l'écran : publier un document
      # ou un lien cloud (« qui est prévenu » compris), les corriger (version
      # d'avant gardée), ranger le coffre à la main, et les gestes groupés.
      #
      # Les FICHIERS (téléverser, remplacer, télécharger le zip) restent hors
      # périmètre de la parité par jeton : `POST /recordings` en multipart couvre
      # le dépôt, rien d'autre ne transporte un octet.
      class VaultItemsController < BaseController
        # GET /vaults/{id} — bounds of `recursive=true`: a tree deeper than this,
        # or holding more items, comes back cut with `truncated: true` rather
        # than as one response nobody can read through the MCP.
        MAX_DEPTH = 20
        MAX_ITEMS = 2_000
        ITEM_TYPES = %w[Document Upload CloudLink].freeze

        # GET /vaults/{id} — 2026-10-13 (Michael's spec). A folder of Docs &
        # Files, its sub-folders and its items, each item serialized like
        # `GET /recordings/{id}` — so an Upload carries its `file` block (signed,
        # expiring `download_url`) and a Document its rich-text `attachments`.
        # `recursive=true` returns the whole tree in one call (every sub-folder
        # with its own `folders` and `items`). Same resolution as every other
        # gesture here: a vault the token cannot open is a 404.
        def show
          vault = recording_of!("Vault", params[:id])
          @tree_sort = VaultOrdering.normalize(params[:sort])
          @items_left = MAX_ITEMS
          @truncated = false
          node = vault_node(vault, recursive: bool(params[:recursive]), depth: 0)
          render json: { vault: node, truncated: @truncated, view: vue_du_lecteur(vault) }
        end

        # PATCH /vaults/{id}/expansion, #569 : ouvrir (`open: true`) ou replier un dossier EN PLACE, pour moi seul.
        # La règle (replier un dossier alors que « garder les dossiers ouverts » est actif fige les autres) est celle
        # de l'écran : `FolderExpansion.basculer!`. Une préférence de lecture : un lecteur d'un projet en lecture
        # seule peut s'en servir.
        def expansion
          dossier = recording_of!("Vault", params[:id])
          FolderExpansion.basculer!(dossier, Current.user, ouvert: bool(params[:open]))
          head :no_content
        end

        # PATCH /vault_folders/keep_open : « garder les dossiers ouverts », une préférence PERSONNELLE : elle ouvre
        # tout tant qu'elle est active et n'écrit aucune ligne d'expansion.
        def keep_open
          Current.user.update!(keep_folders_open: bool(params[:keep_open]))
          render json: { keep_folders_open: Current.user.keep_folders_open? }
        end

        # POST /vaults/{id}/documents — `commit_action` : « draft » enregistre un
        # brouillon, « schedule » + `publish_at` le programme (ISC-159) ; sinon
        # « Publier ce document ».
        def create_document
          vault = recording_of!("Vault", params[:vault_id])
          if %w[draft schedule].include?(params[:commit_action])
            publish_at = Draft.publish_time_in(Current.hub, params[:publish_at])
            if params[:commit_action] == "schedule" && publish_at.nil?
              return render_error("publish_at_required", :unprocessable_content)
            end

            draft = Draft.compose!(user: Current.user, hub: Current.hub, kind: "document", destination: vault,
                                   title: params[:title], body: params[:body], publish_at: publish_at,
                                   notify: params[:notify], notify_user_ids: params[:notify_user_ids])
            return render json: { draft: DraftsController.draft_json(draft) }, status: :created
          end

          recording = Document.post!(vault, creator: Current.user, title: params[:title], body: params[:body],
                                            notify: params[:notify], notify_user_ids: params[:notify_user_ids])
          render_recording(recording, status: :created)
        end

        # PATCH /documents/{id} — la version d'avant est gardée (`Document#revise!`).
        # Le corps absent reste le corps actuel : un PATCH de titre seul ne vide
        # pas le document.
        def update_document
          recording = recording_of!("Document", params[:id])
          doc = recording.recordable
          corps = params.key?(:body) ? params[:body] : doc.body&.to_trix_html
          doc.revise!(author: Current.user, title: params[:title], body: corps)
          render_recording(recording.reload)
        end

        # POST /vaults/{id}/cloud_links — ISC-157.
        def create_cloud_link
          vault = recording_of!("Vault", params[:vault_id])
          notes = params[:notes].nil? ? nil : CorpsRicheAvecPieces.resoudre(params[:notes].to_s, user: Current.user, hub: Current.hub)
          recording = CloudLink.post!(vault, creator: Current.user, url: params[:url], service: params[:service],
                                             notes: notes, title: params[:title],
                                             notify: params[:notify], notify_user_ids: params[:notify_user_ids])
          render_recording(recording, status: :created)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "notes")
        end

        # PATCH /cloud_links/{id} — #817. Les clés absentes gardent leur valeur
        # (l'écran renvoie toujours les quatre ; un client par jeton n'a pas à le
        # faire pour changer une URL).
        def update_cloud_link
          recording = recording_of!("CloudLink", params[:id])
          link = recording.recordable
          link.revise!(actor: Current.user,
                       url: params.key?(:url) ? params[:url] : link.url,
                       service: params.key?(:service) ? params[:service] : link.service,
                       notes: params.key?(:notes) ? params[:notes] : link.notes&.to_trix_html,
                       title: params.key?(:title) ? params[:title] : recording.title)
          render_recording(recording.reload)
        end

        # PATCH /vaults/{id}/reorder — V2 « Sort manually » : `ids` dans l'ordre.
        def reorder
          vault = recording_of!("Vault", params[:id])
          Vault.reorder_children!(vault, params.require(:ids), actor: Current.user)
          head :no_content
        end

        # POST /vaults/{id}/bulk — ISC-154. `download` est écarté : il fabrique un
        # FICHIER (zip), hors du périmètre de la parité par jeton.
        BULK_ACTIONS = (VaultBulk::ACTIONS - %w[download]).freeze

        def bulk
          vault = recording_of!("Vault", params[:vault_id])
          op = params.require(:bulk_action)
          return render_error("unknown_bulk_action", :unprocessable_content, allowed: BULK_ACTIONS) unless BULK_ACTIONS.include?(op)

          lot = VaultBulk.new(vault: vault, actor: Current.user, scope: visible_recordings)
          selection = lot.selection(params[:ids])
          return render_error("empty_selection", :unprocessable_content) if selection.empty?

          count = lot.call(op, selection, target_folder_id: params[:target_folder_id],
                                          title: params[:title], color: params[:color])
          render json: { bulk_action: op, count: count }
        end

        private

        # Ce que l'écran lit de MOI sur ce dossier (jamais des autres) : « garder les dossiers ouverts », les
        # sous-dossiers que j'ai ouverts, et l'archive zip du dossier (v1 `vaults/_archive` : prête, en préparation,
        # disparue du disque, ou jamais demandée). Elle se demande par `GET /vaults/{id}/download` de l'écran.
        def vue_du_lecteur(vault)
          dossier = vault.recordable
          sous_dossiers = vault.children.active.where(recordable_type: "Vault").pluck(:id)
          ouverts = Current.user.keep_folders_open? ? sous_dossiers : FolderExpansion.where(user: Current.user, recording_id: sous_dossiers).pluck(:recording_id)
          etat = if dossier.archive_ready? then "ready"
                 elsif dossier.archive_missing? then "missing"
                 elsif dossier.archive_preparing? then "preparing"
                 else "none"
                 end
          {
            keep_folders_open: Current.user.keep_folders_open?,
            open_folder_ids: ouverts,
            archive: { state: etat, file: (FileDownload.payload(dossier.archive.blob) if etat == "ready") }
          }
        end

        def vault_node(vault, recursive:, depth:)
          node = RecordingResource.new(vault).serializable_hash
          children = vault.children.active
          folders = VaultOrdering.apply(children.where(recordable_type: "Vault"), @tree_sort).preload(:recordable).to_a
          items = vault_items(children)

          node[:folders] = folders.map do |folder|
            if recursive && depth < MAX_DEPTH && !@truncated
              vault_node(folder, recursive: true, depth: depth + 1)
            else
              @truncated = true if recursive
              RecordingResource.new(folder).serializable_hash
            end
          end
          node[:items] = RecordingResource.new(items).serializable_hash
          node
        end

        # Items in screen order: grouped by kind (documents, files, links) for the
        # default sort, as the vault shows them; otherwise the requested sort.
        def vault_items(children)
          scope = children.where(recordable_type: ITEM_TYPES).preload(:recordable)
          if @tree_sort == VaultOrdering::DEFAULT
            scope = scope.order(Arel.sql("CASE recordings.recordable_type WHEN 'Document' THEN 0 WHEN 'Upload' THEN 1 ELSE 2 END"))
          end
          items = VaultOrdering.apply(scope, @tree_sort).limit(@items_left + 1).to_a
          if items.size > @items_left
            @truncated = true
            items = items.first(@items_left)
          end
          @items_left -= items.size
          items
        end
      end
    end
  end
end
