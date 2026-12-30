module Api
  module V1
    # v2 : « Tout » (`Tout`), d'après la v1 « La totale » (`/everything`, #772).
    # Un lanceur à quatre écrans (messages, docs et fichiers, tâches,
    # commentaires) et le contenu de chacun : jusqu'à 50 éléments, filtrables
    # par personne du hub, sur ce que je vois dans le hub courant. La table,
    # le plafond, le filtre et l'isolation sont ceux de l'écran v1, écrits une
    # fois dans `LaTotale`.
    class MyEverythingController < BaseController
      before_action -> { require_scope!(:projecto) }

      # Les types dont l'extrait du corps se montre sous le titre.
      EXCERPT_TYPES = %w[Message InboxForward Comment Answer].freeze

      def index
        render json: { everything: { screens: LaTotale::KEYS.map { |key| screen(key) } } }
      end

      def show
        key = params[:screen].to_s
        return render_not_found unless LaTotale::KEYS.include?(key)

        person_id = LaTotale.person_id(Current.hub, params[:person_id])
        items = LaTotale.items(Current.user, Current.hub, key, person_id: person_id)
        precharger_les_corps(items)
        precharger_les_assignes(items)
        ids = items.map(&:id)
        @commentaires = Recording.comment_counts_for(ids)
        @sous_taches = key == "tasks" ? Recording.subtask_counts_for(ids) : {}
        @fiches_commentaires = key == "comments" ? CommentairesDeTout.new(Current.user).pour(items) : {}
        render json: {
          everything_screen: screen(key).merge(
            limit: LaTotale::PER_GROUP_LIMIT,
            person_id: person_id,
            hub_id: Current.hub.id,
            people: LaTotale.people(Current.hub).map { |u| { id: u.id, name: u.full_name } },
            items: items.map { |r| item(r) }
          )
        }
      end

      private

      def screen(key)
        { key: key, title: I18n.t("everything.screens.#{key}.title"), subtitle: I18n.t("everything.screens.#{key}.subtitle") }
      end

      def item(recording)
        recordable = recording.recordable
        {
          id: recording.id,
          type: recording.recordable_type,
          type_label: type_label(recording),
          title: recording.title.presence,
          project: { id: recording.bucket_id, name: recording.bucket&.name },
          holder: holder(recording),
          creator: { id: recording.creator_id, name: recording.creator&.full_name },
          created_at: recording.created_at,
          completed: recording.recordable_type.in?(%w[Todo Card]) ? !!(recordable.try(:completed?) || recordable.try(:done?)) : nil,
          excerpt: excerpt(recording),
          lien: lien(recording)
        }.merge(details(recording)).merge(@fiches_commentaires.key?(recording.id) ? { commentaire: @fiches_commentaires[recording.id] } : {}).merge(fichier(recording))
      end

      # Ce que la ligne d'un fichier, d'un document ou d'un lien montre et fait,
      # comme la carte du coffre de la v1 (`vaults/_upload_card`, `_item_menu`) :
      # sa vignette et son aperçu (image ou PDF, lus en place), son téléchargement,
      # sa légende, et les adresses de son menu (ouvrir, modifier). `peut_ecrire`
      # est le droit d'écriture du projet de la ligne (la v1 ne rend pas le menu
      # sur un projet qu'on ne fait que lire). La couleur n'est pas offerte : seul
      # un dossier en a une (la v1 ne la propose que si `recordable.respond_to?(:color)`).
      def fichier(recording)
        recordable = recording.recordable
        case recording.recordable_type
        when "Upload"
          file = recordable.file
          return { fichier: { genre: "upload", peut_ecrire: peut_ecrire?(recording), legende: recordable.caption.presence } } unless file.attached?

          type = file.content_type.to_s
          preview = type.start_with?("image/") ? "image" : (type == "application/pdf" ? "pdf" : nil)
          helpers = Rails.application.routes.url_helpers
          { fichier: { genre: "upload", peut_ecrire: peut_ecrire?(recording), legende: recordable.caption.presence,
                       nom: file.filename.to_s, type: type, taille: file.byte_size, apercu: preview,
                       vignette: ApplicationController.helpers.vault_thumbnail_path(file),
                       url_apercu: (helpers.rails_blob_path(file, disposition: "inline", only_path: true) if preview),
                       url_telechargement: helpers.rails_blob_path(file, disposition: "attachment", only_path: true) } }
        when "Document"
          { fichier: { genre: "document", peut_ecrire: peut_ecrire?(recording) } }
        when "CloudLink"
          { fichier: { genre: "lien", peut_ecrire: peut_ecrire?(recording), adresse: recordable.url, service: recordable.try(:service_label) } }
        else
          {}
        end
      end

      def peut_ecrire?(recording)
        @ecriture ||= {}
        @ecriture.fetch(recording.bucket_id) { @ecriture[recording.bucket_id] = recording.bucket.writable_by?(Current.user) ? true : false }
      end

      # Ce que la ligne de l'outil montre, comme l'écran v1 : une tâche ou une
      # carte ses assignés, son échéance, ses commentaires et ses sous-tâches ;
      # un message sa catégorie et ses commentaires.
      def details(recording)
        recordable = recording.recordable
        case recording.recordable_type
        when "Todo", "Card"
          st = @sous_taches[recording.id]
          { assignees: Array(recordable.try(:assignees)).map { |u| { id: u.id, name: u.full_name } },
            due_on: recordable.try(:due_on),
            comments_count: @commentaires.fetch(recording.id, 0),
            subtasks: st && { total: st[:total], done: st[:done] } }
        when "Message", "InboxForward"
          { category: recordable.try(:category_label).presence, comments_count: @commentaires.fetch(recording.id, 0) }
        else
          {}
        end
      end

      # Le contenant, quand il n'est pas la racine de l'outil (la liste d'une
      # tâche, la colonne d'une carte) : deux tâches au même titre dans deux
      # listes restent discernables. Un commentaire nomme ce qu'il commente.
      def holder(recording)
        parent = recording.parent
        return nil if parent.nil? || parent == recording.root_recording

        parent.title.presence || (recording.recordable_type.in?(%w[Comment Answer]) ? type_label(parent) : nil)
      end

      def excerpt(recording)
        return nil unless recording.recordable_type.in?(EXCERPT_TYPES)

        text = recording.recordable.try(:body)&.to_plain_text.to_s.squish
        text.present? ? text.truncate(200, separator: " ") : nil
      end

      # Un commentaire mène à ce qu'il commente.
      def lien(recording)
        target = recording.recordable_type.in?(%w[Comment Answer]) && recording.parent ? recording.parent : recording
        app = LienV2.app_path(target)
        app ? { app: app } : { v1: "/open/recording/#{target.id}" }
      end

      def type_label(recording)
        I18n.t("search.types.#{recording.recordable_type.underscore}", default: recording.recordable_type.safe_constantize&.model_name&.human || recording.recordable_type)
      end

      # Les assignés d'une tâche ou d'une carte, la catégorie d'un message : un
      # lot par classe.
      def precharger_les_assignes(items)
        items.map(&:recordable).compact.group_by(&:class).each do |klass, batch|
          assocs = %i[assignees message_category].select { |name| klass.reflect_on_association(name) }
          next if assocs.empty?

          ActiveRecord::Associations::Preloader.new(records: batch, associations: assocs).call
        end
      end

      # Le corps riche vit dans sa propre table : un lot par classe, jamais une
      # requête par ligne.
      def precharger_les_corps(items)
        uploads = items.map(&:recordable).select { |r| r.is_a?(Upload) }
        ActiveRecord::Associations::Preloader.new(records: uploads, associations: { file_attachment: :blob }).call if uploads.any?
        items.map(&:recordable).compact.group_by(&:class).each do |klass, batch|
          next unless klass.reflect_on_association(:rich_text_body)

          ActiveRecord::Associations::Preloader.new(records: batch, associations: :rich_text_body).call
        end
      end
    end
  end
end
