# frozen_string_literal: true

module Api
  module V1
    # Bibliothèque du collectif — hors projet. Membres actifs seulement.
    class MyBibliothequeController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :exiger_membre_actif!
      rescue_from Bibliotheque::AccesRefuse, with: :render_acces_refuse

      class VerrouillerSoiMeme < StandardError; end

      # GET /my/library — racine
      def show
        page = BibliothequeDuHub.new(Current.user, current_hub)
        render json: { bibliotheque: page.as_json_dossier(page.dossier!) }
      end

      # GET /my/library/folders/:id
      def dossier
        page = BibliothequeDuHub.new(Current.user, current_hub)
        render json: { bibliotheque: page.as_json_dossier(page.dossier!(params[:id])) }
      end

      # POST /my/library/folders
      def create_dossier
        page = BibliothequeDuHub.new(Current.user, current_hub)
        parent = page.dossier!(params[:parent_id])
        refute_lecture_seule!(parent)
        recording = Recording.compose!(
          bucket: page.library, creator: Current.user, parent: parent,
          recordable: Vault.new(color: color_param), title: title_param
        )
        render json: { dossier: page.as_json_item(recording) }, status: :created
      end

      # PATCH /my/library/folders/:id — titre, couleur, groupes
      def update_dossier
        page = BibliothequeDuHub.new(Current.user, current_hub)
        dossier = page.dossier!(params[:id])
        refute_lecture_seule!(dossier)
        raise ActiveRecord::RecordNotFound if dossier.id == page.library.root_recording_id && params.key?(:group_ids)

        Recording.transaction do
          dossier.update!(title: title_param) if params.key?(:title)
          dossier.recordable.update!(color: color_param) if params.key?(:color)
          if params.key?(:group_ids)
            ids = Array(params[:group_ids]).compact_blank.map(&:to_i).uniq
            groupes = current_hub.groups.where(id: ids)
            raise ActiveRecord::RecordInvalid, dossier if groupes.size != ids.size
            # Restreindre à des groupes dont on ne fait pas partie fermerait le
            # dossier à soi-même : plus personne ne pourrait rouvrir la porte d'ici.
            if ids.any? && !GroupMembership.exists?(user_id: Current.user.id, group_id: ids)
              raise VerrouillerSoiMeme
            end

            VaultGroupGrant.where(recording_id: dossier.id).where.not(group_id: ids).delete_all
            ids.each { |gid| VaultGroupGrant.find_or_create_by!(recording_id: dossier.id, group_id: gid) }
          end
        end
        render json: { bibliotheque: page.as_json_dossier(dossier.reload) }
      rescue VerrouillerSoiMeme
        render_error("would_lock_you_out", :unprocessable_content, field: "group_ids")
      end

      # GET /my/library/search?q=…&folder_id=… — par nom, dans un dossier et ses sous-dossiers
      def search
        page = BibliothequeDuHub.new(Current.user, current_hub)
        dossier = page.dossier!(params[:folder_id])
        render json: { items: page.recherche(params[:q], dossier) }
      end

      # PATCH /my/library/items/:id { title } — renommer un dossier, un fichier, un document ou un lien
      def rename_item
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: BibliothequeDuHub::TYPES_RANGES)
        return render_error("root_untouchable", :unprocessable_content) if recording.id == page.library.root_recording_id

        refute_lecture_seule!(recording)
        recording.update!(title: title_param)
        recording.record_event!(actor: Current.user, action: "renamed")
        render json: { item: page.as_json_item(recording.reload) }
      end

      # POST /my/library/move { ids, folder_id } — ranger une sélection dans un autre dossier.
      # Chaque élément est relu dans la Bibliothèque, visible et modifiable par qui
      # demande ; un dossier ne part ni dans lui-même ni sous lui-même.
      def move
        page = BibliothequeDuHub.new(Current.user, current_hub)
        destination = page.dossier!(params.require(:folder_id))
        refute_lecture_seule!(destination)

        deplaces = []
        refus = []
        page.selection!(params[:ids]).each do |recording|
          if recording.parent_id == destination.id
            refus << { id: recording.id, code: "already_there" }
          elsif recording.id == destination.id || recording.under_self?(destination)
            refus << { id: recording.id, code: "into_itself" }
          elsif recording.update(parent: destination)
            recording.record_event!(actor: Current.user, action: "moved", details: { "to_folder_id" => destination.id })
            deplaces << recording
          else
            refus << { id: recording.id, code: "invalid" }
          end
        end
        render json: { moved: deplaces.map { page.as_json_item(_1) }, failures: refus, folder: { id: destination.id, title: destination.title } }
      end

      # POST /my/library/trash { ids } — mettre une sélection à la corbeille.
      # Un dossier part seul : ce qu'il contient le suit sans changer d'état, et revient avec lui.
      def trash
        page = BibliothequeDuHub.new(Current.user, current_hub)
        jetes = page.selection!(params[:ids]).each do |recording|
          recording.trash!
          recording.record_event!(actor: Current.user, action: "trashed")
        end
        render json: { trashed: jetes.map(&:id) }
      end

      # POST /my/library/restore { ids } — sortir de la corbeille (« Annuler » juste après, ou la page Corbeille).
      def restore
        page = BibliothequeDuHub.new(Current.user, current_hub)
        rendus = page.selection!(params[:ids], statut: "trashed").each do |recording|
          recording.restore!
          recording.record_event!(actor: Current.user, action: "restored")
        end
        render json: { restored: rendus.map { page.as_json_item(_1) } }
      end

      # GET /my/library/trash — la corbeille de la Bibliothèque
      def trash_index
        page = BibliothequeDuHub.new(Current.user, current_hub)
        render json: { items: page.corbeille }
      end

      # POST /my/library/purge { ids } — supprimer définitivement des éléments déjà à la corbeille.
      # POST /my/library/purge { all: true } — vider la corbeille.
      def purge
        page = BibliothequeDuHub.new(Current.user, current_hub)
        ids = ActiveModel::Type::Boolean.new.cast(params[:all]) ? page.corbeille.map { _1[:id] } : params[:ids]
        return render json: { purged: [] } if Array(ids).empty?

        partis = page.selection!(ids, statut: "trashed").select do |recording|
          recording.destroy!
          true
        rescue ActiveRecord::ActiveRecordError => e
          Rails.error.report(e, context: { recording_id: recording.id }, handled: true)
          false
        end
        render json: { purged: partis.map(&:id) }
      end

      # POST /my/library/uploads/:id/version { signed_id } — « Nouvelle version » d'un fichier.
      # L'ancien fichier reste dans l'historique des versions.
      def create_upload_version
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "Upload")
        refute_lecture_seule!(recording)
        blob = ApiDirectUpload.blob_for!(params.require(:signed_id), user: Current.user, hub: current_hub,
                                                                     purpose: ApiDirectUpload::PROJECT_UPLOAD_PURPOSE)
        recording.recordable.replace_with!(blob, author: Current.user)
        recording.update!(title: blob.filename.to_s) if ActiveModel::Type::Boolean.new.cast(params[:rename])
        recording.touch
        recording.record_event!(actor: Current.user, action: "new_version")
        render json: { upload: page.as_json_upload(recording.reload) }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.respond_to?(:code) ? e.code : "invalid", :unprocessable_content)
      rescue ActiveRecord::RecordInvalid
        render_error("too_large", :unprocessable_content)
      end

      # POST /my/library/uploads/:id/convert_to_pdf : the PDF replaces the .docx,
      # which stays in the versions. In the background: the file says where it stands.
      def convert_upload_to_pdf
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "Upload")
        refute_lecture_seule!(recording)
        return render_error("not_convertible", :unprocessable_content) unless recording.recordable.convertible_to_pdf?

        recording.recordable.request_pdf_conversion!(author: Current.user)
        render json: { upload: page.as_json_upload(recording.reload) }, status: :accepted
      end

      # POST /my/library/folders/:id/archive { ids } — « Télécharger » une sélection en zip.
      # Les sous-dossiers restreints n'y entrent jamais : l'archive reste sur le
      # dossier, lisible par tous ceux qui le voient (VaultZipJob).
      def archive
        page = BibliothequeDuHub.new(Current.user, current_hub)
        dossier = page.dossier!(params[:id])
        ids = Array(params[:ids]).compact_blank.map(&:to_i)
        selection = page.enfants(dossier).select { |r| ids.empty? || ids.include?(r.id) }
        selection = selection.reject { |r| r.recordable_type == "Vault" && VaultGroupGrant.exists?(recording_id: r.id) }
        return render_error("empty_selection", :unprocessable_content) if selection.empty?

        vue = dossier.recordable
        vue.archive.purge if vue.archive.attached?
        vue.update!(archive_requested_at: Time.current)
        VaultZipJob.perform_later(vault_recording_id: dossier.id, user_id: Current.user.id,
                                  only_ids: ids.empty? ? nil : selection.map(&:id))
        render json: { count: selection.size, archive: { state: "preparing" } }, status: :accepted
      end

      # GET /my/library/folders — tous les dossiers où ranger, à plat, dans l'ordre de l'arbre
      def folders
        page = BibliothequeDuHub.new(Current.user, current_hub)
        render json: { folders: page.arbre_des_dossiers }
      end

      # GET /my/library/groups — les groupes du hub, pour restreindre un dossier
      def groups
        page = BibliothequeDuHub.new(Current.user, current_hub)
        render json: { groups: page.groupes_du_hub }
      end

      # POST /my/library/uploads
      def create_uploads
        page = BibliothequeDuHub.new(Current.user, current_hub)
        parent = page.dossier!(params[:parent_id])
        refute_lecture_seule!(parent)
        ids = Array(params[:signed_ids]).compact_blank
        return render_error("files_required", :unprocessable_content) if ids.empty?
        return render_error("too_many_files", :unprocessable_content, max: 50) if ids.size > 50

        poses = []
        echecs = []
        ids.each do |signed_id|
          blob = ApiDirectUpload.blob_for!(signed_id, user: Current.user, hub: current_hub,
                                                       purpose: ApiDirectUpload::PROJECT_UPLOAD_PURPOSE)
          recording = Recording.compose!(
            bucket: page.library, creator: Current.user, parent: parent,
            recordable: Upload.new, title: blob.filename.to_s
          )
          recording.recordable.file.attach(blob)
          recording.recordable.save!
          poses << recording
        rescue ApiDirectUpload::Refused, ActiveRecord::RecordInvalid => e
          echecs << { signed_id: signed_id, code: e.respond_to?(:code) ? e.code : "invalid" }
        end
        return render json: { uploads: poses.map { page.as_json_item(_1) }, failures: echecs }, status: :created if poses.any?

        render json: { error: { code: "no_file_added" }, uploads: [], failures: echecs }, status: :unprocessable_content
      end

      # GET /my/library/uploads/:id
      def show_upload
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "Upload")
        render json: { upload: page.as_json_upload(recording) }
      end

      # POST /my/library/cloud_links
      def create_cloud_link
        page = BibliothequeDuHub.new(Current.user, current_hub)
        parent = page.dossier!(params[:parent_id])
        refute_lecture_seule!(parent)
        return render_error("url_required", :unprocessable_content, field: "url") if params[:url].blank?

        recording = CloudLink.post!(
          parent, creator: Current.user,
          url: UrlWeb.normaliser(params[:url]),
          service: params[:service].presence,
          notes: params[:notes].to_s,
          title: params[:title].to_s.strip,
          notify: "none"
        )
        # CloudLink.post! uses the vault's bucket — parent is already in the library.
        render json: { cloud_link: page.as_json_item(recording) }, status: :created
      rescue ActiveRecord::RecordInvalid
        render_error("url_invalid", :unprocessable_content, field: "url")
      end

      # GET /my/library/cloud_links/:id
      def show_cloud_link
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "CloudLink")
        render json: { cloud_link: page.as_json_cloud_link(recording) }
      end

      # POST /my/library/documents
      def create_document
        page = BibliothequeDuHub.new(Current.user, current_hub)
        parent = page.dossier!(params[:parent_id])
        refute_lecture_seule!(parent)
        return render_error("title_required", :unprocessable_content) if params[:title].blank?

        recording = Document.post!(
          parent, creator: Current.user,
          title: params[:title], body: params[:body].to_s, notify: "none"
        )
        render json: { document: { id: recording.id } }, status: :created
      end

      # GET /my/library/documents/:id
      def show_document
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "Document")
        render json: { document: page.as_json_document(recording) }
      end

      # POST /my/library/import — détacher un élément du coffre projet
      def importer
        page = BibliothequeDuHub.new(Current.user, current_hub)
        destination = page.dossier!(params[:parent_id])
        refute_lecture_seule!(destination)

        source = Recording.openable_by(Current.user, current_hub)
                         .where(bucket_type: "Project", recordable_type: Recording::LIBRARY_MIGRATABLE_TYPES)
                         .find(params[:recording_id])
        source.move_to_library!(destination, actor: Current.user)
        render json: { item: page.as_json_item(source.reload) }, status: :ok
      rescue ArgumentError => e
        render_error("import_refused", :unprocessable_content, message: e.message)
      rescue Project::ReadOnlyAccess
        render_error("read_only_project", :forbidden)
      end

      # PATCH /my/library/documents/:id — titre + corps HTML (co-édition Yjs synce aussi)
      def update_document
        page = BibliothequeDuHub.new(Current.user, current_hub)
        recording = page.element!(params[:id], types: "Document")
        refute_lecture_seule!(recording)
        return render_error("title_required", :unprocessable_content) if params.key?(:title) && params[:title].blank?

        doc = recording.recordable
        body = params.key?(:body) ? params[:body].to_s : doc.body&.body
        # Background flush (leave page): never wipe existing ActionText with empty HTML.
        if params[:background].present? && html_vide?(body) && doc.body&.to_plain_text.to_s.strip.present?
          return render json: { document: page.as_json_document(recording) }
        end

        doc.revise!(author: Current.user, title: params[:title], body: body)
        render json: { document: page.as_json_document(recording.reload) }
      end

      private

      def exiger_membre_actif!
        return if Bibliotheque.membre_actif?(Current.user, current_hub)

        render_error("bibliotheque_forbidden", :forbidden)
      end

      def refute_lecture_seule!(recording)
        raise Bibliotheque::AccesRefuse, recording.bucket unless Bibliotheque.peut_ecrire?(Current.user, recording)
      end

      def render_acces_refuse
        render_error("bibliotheque_forbidden", :forbidden)
      end

      def title_param
        params.require(:title).to_s.strip.presence || raise(ActionController::ParameterMissing, :title)
      end

      def color_param
        color = params[:color].presence
        return nil if color.nil?
        return color if Vault::COLORS.include?(color)

        raise ActionController::ParameterMissing, :color
      end

      def html_vide?(html)
        ActionText::Content.new(html.to_s).to_plain_text.strip.empty?
      end
    end
  end
end
