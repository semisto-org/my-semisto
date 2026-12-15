module Api
  module V1
    module Contenu
      # L'outil To-dos par jeton, côté CONTENANTS (`TodolistsController`,
      # `TodoGroupsController`, `TodosetsController`,
      # `TodolistTemplateCopiesController`, `HillChartsController`) : listes,
      # groupes, leur ordre, le suivi sur la colline et ses mises à jour, le
      # déplacement de l'outil entier et la dépose d'un modèle de liste.
      class TodolistsController < BaseController
        # POST /todosets/{id}/todolists
        def create
          todoset = recording_of!("Todoset", params[:todoset_id])
          # La description d'une liste neuve passe par la même porte que celle d'une
          # liste corrigée : un fichier neuf est le mien et celui de ce hub, une
          # pièce vue ailleurs (un sgid) n'entre jamais.
          description = params[:description]
          description = CorpsRicheAvecPieces.resoudre(description.to_s, user: Current.user, hub: Current.hub) if description.present?
          list = Todolist.add_to!(todoset, creator: Current.user, title: params.require(:title),
                                           description: description,
                                           track_on_hill: bool(params[:track_on_hill]))
          render_recording(list, status: :created)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "description")
        end

        # PATCH /todolists/{id} — titre et description (`rename!`), et/ou la
        # position sur la colline (`hill_position`, 0..100), par clé présente.
        def update
          list = recording_of!("Todolist", params[:id])
          renommage = present_keys(:title, :description)
          exiger_corps_relisible!("description_not_editable", "description", params.key?(:description), list.recordable.description)
          # La description garde ses fichiers joints : gardés, neufs (envoi
          # direct) ou retirés, comme un message de projet.
          if renommage[:description].present?
            renommage[:description] = CorpsRicheAvecPieces.resoudre(renommage[:description].to_s, user: Current.user, hub: Current.hub,
                                                                    existants: CorpsRicheAvecPieces.sgids_de(list.recordable.description))
          end
          list.recordable.rename!(renommage) if renommage.any?
          list.recordable.update!(hill_position: params[:hill_position]) if params.key?(:hill_position)
          render_recording(list.reload)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "description")
        end

        # POST|DELETE /todolists/{id}/hill — ISC-136 : suivre la liste sur la
        # colline (couleur stable attribuée par le modèle), ou ne plus la suivre.
        def track
          list = recording_of!("Todolist", params[:id])
          list.recordable.track_on_hill!(list.parent)
          render_recording(list.reload, status: :created)
        end

        def untrack
          list = recording_of!("Todolist", params[:id])
          list.recordable.untrack_on_hill!
          render_recording(list.reload)
        end

        # PATCH /todosets/{id}/todolists/reorder — #738 : l'ordre COMPLET.
        def reorder
          todoset = recording_of!("Todoset", params[:todoset_id])
          Todolist.reorder_in!(todoset, order_entries, scope: visible_recordings)
          head :no_content
        end

        # POST /todolists/{id}/todo_groups — #649.
        def create_group
          list = recording_of!("Todolist", params[:todolist_id])
          group = TodoGroup.add_to!(list, creator: Current.user, title: params.require(:title))
          render_recording(group, status: :created)
        end

        # PATCH /todo_groups/{id}
        def update_group
          group = recording_of!("TodoGroup", params[:id])
          group.recordable.rename!(params.require(:title))
          render_recording(group.reload)
        end

        # PATCH /todolists/{id}/todo_groups/reorder
        def reorder_groups
          list = recording_of!("Todolist", params[:todolist_id])
          TodoGroup.reorder_in!(list, order_entries, scope: visible_recordings)
          head :no_content
        end

        # POST /todolists/{id}/demote — the list becomes a group of
        # `target_todolist_id` (same To-dos tool), with its to-dos and comments.
        def demote
          list = recording_of!("Todolist", params[:id])
          target = recording_of!("Todolist", params.require(:target_todolist_id))
          render_recording(TodoRegrouping.demote!(list, into: target, actor: Current.user).reload)
        rescue TodoRegrouping::Refused => e
          render_error("not_regroupable", :unprocessable_content, message: e.message)
        end

        # POST /todo_groups/{id}/promote — the group becomes a list of its tool.
        def promote
          group = recording_of!("TodoGroup", params[:id])
          render_recording(TodoRegrouping.promote!(group, actor: Current.user).reload)
        rescue TodoRegrouping::Refused => e
          render_error("not_regroupable", :unprocessable_content, message: e.message)
        end

        # POST /todosets/{id}/move — ISC-889 : toutes les listes (et les tâches
        # libres) de l'outil vers un autre projet (`move_tool_contents_to!`).
        # La cible se résout dans ce que le jeton peut ouvrir ; l'écriture y est
        # refusée par la garde du modèle (403 `read_only_project`).
        def move_todoset
          todoset = recording_of!("Todoset", params[:id])
          target = openable_projects.find(params.require(:target_project_id))
          todoset.move_tool_contents_to!(target, actor: Current.user)
          arrivee = target.tools.find_by(kind: "todoset")&.root_recording
          render json: { moved: true, target_project_id: target.id, todoset_id: arrivee&.id }
        end

        # GET /todolist_templates — la bibliothèque du hub (le choix de l'écran).
        def templates
          rows = current_hub.todolist_templates.ordered.includes(:items).map do |t|
            { id: t.id, name: t.name, items_count: t.items.size }
          end
          render json: { todolist_templates: rows }
        end

        # POST /todosets/{id}/template_copies — dépose un modèle (`instantiate!`),
        # `anchor` (date) illisible → aujourd'hui, comme l'écran.
        def copy_template
          todoset = recording_of!("Todoset", params[:todoset_id])
          template = current_hub.todolist_templates.find(params.require(:template_id))
          list = template.instantiate!(todoset: todoset, actor: Current.user, anchor: parse_anchor(params[:anchor]))
          render_recording(list, status: :created)
        end

        # POST /todosets/{id}/hill_chart_updates — ISC-139/140/141 :
        # `positions: { "<todolist_id>" => 0..100 }`, note, « qui est prévenu ».
        def hill_chart_update
          todoset = recording_of!("Todoset", params[:todoset_id])
          snapshot = HillChartSnapshot.record!(todoset, actor: Current.user, dragged: positions,
                                                        note: params[:note], notify: params[:notify],
                                                        notify_user_ids: params[:notify_user_ids])
          render_recording(snapshot, status: :created)
        end

        private

        def parse_anchor(valeur)
          Date.parse(valeur.to_s)
        rescue ArgumentError, TypeError
          Date.current
        end

        def positions
          raw = params[:positions]
          return {} if raw.blank?

          raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
        end
      end
    end
  end
end
