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

      # Les messages et les docs, fichiers, tâches qui ont leur page React s'y
      # ouvrent ; le reste dans la v1, par la porte /ouvrir.
      APP_PATHS = {
        "Message" => "messages",
        "Document" => "documents/document",
        "Upload" => "documents/fichier",
        "CloudLink" => "documents/lien",
        "Todo" => "todos"
      }.freeze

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
        render json: {
          everything_screen: screen(key).merge(
            limit: LaTotale::PER_GROUP_LIMIT,
            person_id: person_id,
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
        }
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
        cible = recording.recordable_type.in?(%w[Comment Answer]) && recording.parent ? recording.parent : recording
        segment = APP_PATHS[cible.recordable_type]
        segment ? { app: "/projets/#{cible.bucket_id}/#{segment}/#{cible.id}" } : { v1: "/ouvrir/recording/#{cible.id}" }
      end

      def type_label(recording)
        I18n.t("search.types.#{recording.recordable_type.underscore}", default: recording.recordable_type.safe_constantize&.model_name&.human || recording.recordable_type)
      end

      # Le corps riche vit dans sa propre table : un lot par classe, jamais une
      # requête par ligne.
      def precharger_les_corps(items)
        items.map(&:recordable).compact.group_by(&:class).each do |klass, lot|
          next unless klass.reflect_on_association(:rich_text_body)

          ActiveRecord::Associations::Preloader.new(records: lot, associations: :rich_text_body).call
        end
      end
    end
  end
end
