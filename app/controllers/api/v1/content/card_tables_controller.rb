module Api
  module V1
    module Content
      # Le tableau de cartes par jeton, au geste près de l'écran
      # (`CardColumnsController`, `CardsController`) : colonnes (créer avant
      # « Terminé », régler, archiver, jeter vide, réordonner) et cartes (poser
      # avec sous-tâches et avis aux guetteurs, corriger par clé présente).
      #
      # Déplacer une carte de colonne existe déjà : `PATCH /recordings/{id}/column`.
      # Replier une colonne est un état d'UI PERSONNEL — hors parité par jeton.
      class CardTablesController < BaseController
        # 422 not_project_members : un assigné (carte ou sous-tâche) qui ne voit
        # pas le projet, refusé avant toute écriture, comme les tâches.
        rescue_from TodoComposer::NotProjectMembers do |e|
          render_error("not_project_members", :unprocessable_content, user_ids: e.user_ids)
        end

        # POST /card_tables/{id}/columns
        def create_column
          table = recording_of!("CardTable", params[:card_table_id])
          column = CardColumn.add_to!(table, creator: Current.user, title: params.require(:title))
          render_recording(column, status: :created)
        end

        # PATCH /card_columns/{id} — titre (si renommable), couleur, « En attente »
        # (colonnes de travail). Un réglage interdit par la matrice : 403 nommé.
        def update_column
          column = recording_of!("CardColumn", params[:id])
          column.recordable.configure!(present_keys(:title, :color, :on_hold_enabled))
          render_recording(column.reload)
        rescue CardColumn::Locked => e
          render_error("column_locked", :forbidden, setting: e.message)
        end

        # POST /card_columns/{id}/archive — ISC-131.3 : une colonne de travail
        # seulement, et elle emmène ses cartes (ISC-363).
        def archive_column
          column = recording_of!("CardColumn", params[:id])
          return render_error("column_locked", :forbidden, setting: "archive") unless column.recordable.removable?

          column.archive_with_children!
          render_recording(column.reload)
        end

        # DELETE /card_columns/{id} — corbeille d'une colonne de travail VIDE.
        def destroy_column
          column = recording_of!("CardColumn", params[:id])
          return render_error("column_locked", :forbidden, setting: "trash") unless column.recordable.removable?
          return render_error("column_not_empty", :unprocessable_content) if column.recordable.holds_cards?

          column.trash!
          head :no_content
        end

        # PATCH /card_tables/{id}/columns/reorder — ISC-362 : la séquence est
        # reconstruite (les colonnes système ne bougent jamais).
        def reorder_columns
          table = recording_of!("CardTable", params[:card_table_id])
          sequence = CardColumn.reorder_in!(table, order_entries.map { |e| e[:id] }, actor: Current.user)
          render json: { order: sequence.map(&:id) }
        end

        # POST /card_columns/{id}/cards — `subtasks: [{ title, due_on, assignee_ids }]`.
        def create_card
          column = recording_of!("CardColumn", params[:card_column_id])
          content = params[:content].nil? ? nil : RichBodyWithAttachments.resolve(params[:content].to_s, user: Current.user, hub: Current.hub)
          card = Card.post!(column, creator: Current.user, title: params.require(:title), due_on: params[:due_on],
                                    content: content, assignee_ids: params[:assignee_ids],
                                    subtasks: subtask_rows)
          render_recording(card, status: :created)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "content")
        end

        # PATCH /cards/{id} — titre, échéance, contenu, assignés, par clé présente.
        # Le contenu garde ses fichiers joints (`<action-text-attachment sgid>`), en
        # prend de neufs (`signed-id`, de `POST /direct_uploads`) et lâche ceux qu'il
        # ne porte plus ; 422 invalid_signed_id / upload_incomplete pour un fichier
        # qui n'est pas celui de la personne dans ce hub.
        def update_card
          card = recording_of!("Card", params[:id])
          fields = present_keys(:title, :due_on, :content, :assignee_ids)
          require_readable_body!("body_not_editable", "content", fields.key?(:content), card.recordable.content)
          if fields.key?(:content)
            fields[:content] = RichBodyWithAttachments.resolve(fields[:content], user: Current.user, hub: Current.hub,
                                                                               existants: RichBodyWithAttachments.sgids_of(card.recordable.content))
          end
          card.recordable.revised!(fields)
          render_recording(card.reload)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "content")
        end

        private

        def subtask_rows
          Array(params[:subtasks]).map do |row|
            row.respond_to?(:permit) ? row.permit(:title, :due_on, assignee_ids: []).to_h : row
          end
        end
      end
    end
  end
end
