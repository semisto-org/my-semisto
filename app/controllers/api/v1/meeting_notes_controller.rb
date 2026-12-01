module Api
  module V1
    # ISC-812/822 — les notes de réunion d'un événement, joignables par l'API :
    # lire TOUTES (quiconque voit l'événement lit les notes, comme à l'écran),
    # écrire LA SIENNE — POST crée implicitement/upserte la note du porteur du
    # jeton, PATCH corrige une note par id. L'annexe MeetingNote s'expose via
    # SON recording (patron AgendaItems/CampfireLines), jamais en ressource
    # parallèle.
    #
    # La garde auteur (D7) N'EST PAS réécrite ici : elle vit au modèle
    # (`MeetingNote`, before_save/before_destroy) et ce contrôleur ne fait que
    # la TRADUIRE — un porteur de jeton qui vise la note d'un AUTRE reçoit un
    # 403 `author_only`, quelle que soit la porte qu'il emprunte.
    class MeetingNotesController < BaseController
      before_action { require_scope!(:projecto) }

      rescue_from MeetingNote::NotAuthor, with: :author_only

      def index
        render json: { meeting_notes: entry.meeting_notes.includes(:user).map { |n| serialize(n) } }
      end

      # LA MIENNE, créée à la première écriture (même sémantique que l'écran) :
      # un second POST retrouve la note existante et la réécrit — idempotent.
      def create
        note = entry.meeting_notes.find_or_initialize_by(user_id: Current.user.id)
        nouvelle = note.new_record?
        note.update!(body: params.require(:body))
        render json: { meeting_note: serialize(note) }, status: (nouvelle ? :created : :ok)
      rescue ActiveRecord::RecordNotUnique
        retry
      end

      def update
        note = entry.meeting_notes.find(params[:id])
        note.update!(body: params.require(:body))
        render json: { meeting_note: serialize(note) }
      end

      # ISC-1050 (#1162) — IMPORTER UN .docx COMME MA NOTE, en multipart.
      #
      # Parité de geste avec l'écran, à la lettre : le MÊME service (`WordImport`),
      # le MÊME upsert de MA note, les MÊMES deux modes. C'est aussi par ici que
      # les anciennes notes Word rentreront en masse — un script, pas un écran.
      #
      # Les refus du service sont des exceptions NOMMÉES : elles sortent en
      # codes d'erreur nommés, jamais en `invalid` fourre-tout.
      def import
        document = WordImport.lire!(params[:file])
        note = entry.meeting_notes.find_or_initialize_by(user_id: Current.user.id)
        nouvelle = note.new_record?
        note.update!(body: corps_importe(note, document))
        render json: { meeting_note: serialize(note.reload), warnings: document.warnings },
               status: (nouvelle ? :created : :ok)
      rescue ActiveRecord::RecordNotUnique
        retry
      rescue WordImport::Error => e
        code, statut = ERREURS.fetch(e.class, [ "unreadable_docx", :unprocessable_entity ])
        render_error(code, statut)
      end

      private

      # `mode` = append (défaut) | replace — la même règle que l'écran, tenue
      # au même endroit (`WordImport.joindre` rabote les blocs vides de la fin).
      def corps_importe(note, document)
        return document.to_html if params[:mode].to_s == "replace"

        WordImport.joindre(note.body&.body&.to_html, document.to_html)
      end

      # 413 en NOMBRE et non en symbole : Rack a renommé `:payload_too_large`
      # en `:content_too_large`, et le code, lui, ne bouge pas.
      ERREURS = {
        WordImport::MissingFile => [ "param_missing", :bad_request ],
        WordImport::UnsupportedFile => [ "unsupported_file", :unsupported_media_type ],
        WordImport::TooLarge => [ "file_too_large", 413 ],
        WordImport::Unreadable => [ "unreadable_docx", :unprocessable_entity ],
        WordImport::EmptyDocument => [ "empty_document", :unprocessable_entity ]
      }.freeze

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def author_only = render_error("author_only", :forbidden)

      def serialize(note)
        {
          id: note.id,
          user_id: note.user_id,
          user_name: note.user.full_name, # #1063 (ISC-968 c) — nom complet
          # Les deux formats : le HTML est la vérité (c'est lui qu'on réécrit),
          # le texte brut épargne un parsing aux clients qui ne font que lire.
          body_html: note.body.body&.to_html,
          body: note.body.to_plain_text,
          created_at: note.created_at,
          updated_at: note.updated_at
        }
      end
    end
  end
end
