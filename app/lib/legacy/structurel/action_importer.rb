module Legacy
  module Structurel
    # Structurel — `action` → `Todo` (to-dos hiérarchiques MULTI-PORTEURS).
    #
    # La matrice des porteurs legacy, mappée fidèlement à ce que la cible permet :
    #   • task_list_id présent (61 lignes, parfois EN PLUS d'un pole_project) →
    #     la Todolist importée de cette liste (le contenant le plus fin gagne) ;
    #   • sinon training_id / pole_project_id / guild_id (178) → une Todolist
    #     « Actions importées » du todoset du projet porteur (créée au besoin,
    #     idempotente par titre) ;
    #   • sinon (263 orphelines) → la Todolist « Actions importées » du HQ.
    #
    # HIÉRARCHIE : parent_id (8 enfants, aucun petit-enfant au snapshot) → la
    # cible n'a pas de sous-to-dos ; mappé sur Todo.group_name = titre du parent
    # (groupes de liste, parité Basecamp). Parent pas encore importé → group_name
    # réparé au rejeu (enrich ne remplit que les champs vides).
    #
    # STATUTS (FR/EN mêlés au snapshot) : « Terminé »/« done » → coché ;
    # « Annulé » → coché + note « Statut legacy : Annulé » (clos sans être fait —
    # pas de champ cancelled cible) ; « En attente »/« En cours »/« todo »/NULL
    # → ouvert. completed_at = updated_at (pas de date de complétion legacy),
    # completer inconnu → nil.
    #
    # ASSIGNATION : assignee_name (dénormalisé, AUCUNE FK) → rapprochement
    # déterministe par nom (MemberNameMatching : numérique/surcharge/slug
    # unique) → TodoAssignment ; ambigu ou introuvable → non résolu (loggé sous
    # fk assignee_name, arbitrable via la surcharge au rejeu).
    #
    # NON MAPPÉES (rapport de PR) : action_type (Fiscalité/Facturation/
    # Financement — 19 lignes, pas de champ catégorie cible), priority, tags,
    # time_minutes, notion_* (panier Phase 11).
    class ActionImporter < BaseImporter
      include MemberNameMatching

      DONE_STATUSES = %w[Terminé done].freeze
      CANCELLED_STATUS = "Annulé".freeze
      FALLBACK_LIST_TITLE = "Actions importées".freeze

      def initialize(hub:, creator:, member_overrides: {}, member_email_overrides: {})
        @member_overrides = member_overrides.transform_keys(&:to_s)
        @member_email_overrides = member_email_overrides.transform_keys(&:to_s)
        @fallback_lists = {}
        @mirrored_tasks = 0
        super(hub: hub, creator: creator)
      end

      attr_reader :mirrored_tasks

      def legacy_table = "actions"
      def target_class = Todo

      private

      # `due_on` enrichissable au rejeu ; l'état coché appartient à la prod
      # vivante. #649 — le GROUPE n'est plus un attribut du Todo mais un
      # `TodoGroup`, entité : son healing au rejeu se fait par RE-PARENTAGE
      # (`after_import_row`), pas par un attribut de plus ici.
      def attributes(row)
        { due_on: row[:due_date].presence }.compact
      end

      def build_record(_attrs, row)
        list = parent_list_recording(row)
        return nil unless list

        # #649 — l'action parente donnait un `group_name` ; elle donne désormais
        # un `TodoGroup` de la liste, créé au besoin. La tâche naît DEDANS.
        parent = group_container(list, parent_group_name(row)) || list

        # DÉDUP tasks↔actions (constaté par Michael au smoke 2026-07-06) : la table
        # legacy `actions` vient de l'import Notion (« Actions (DB) », notion_id
        # présent) pendant que `tasks` était le système natif — les MÊMES items
        # réels existent souvent dans les deux (275 noms partagés / 502). Une
        # action dont le projet cible contient déjà un Todo issu de `tasks` au
        # même titre normalisé est un MIROIR : on ne la compose pas (la version
        # `tasks` porte l'assigné par FK, plus fiable que notre rapprochement par
        # nom). Comptée dans #mirrored_tasks — même approche que la dédup des 711
        # timesheets Design::Project.
        if (twin = mirror_task_todo(parent.bucket, row[:name]))
          @mirrored_tasks += 1
          Rails.logger.info("[Legacy::Structurel::ActionImporter] MIROIR actions##{row[:id]} ≡ tasks (todo##{twin.id}) — non composé")
          return nil
        end

        done = DONE_STATUSES.include?(row[:status].to_s)
        cancelled = row[:status].to_s == CANCELLED_STATUS
        Recording.compose!(
          bucket: parent.bucket, creator: creator, parent: parent,
          recordable: Todo.new(
            completed: done || cancelled,
            completed_at: (row[:updated_at] if done || cancelled),
            due_on: row[:due_date].presence,
            notes: (Flatten.line("Statut legacy", CANCELLED_STATUS) if cancelled),
            **timestamp_attributes(row)
          ),
          title: row[:name].presence || "(Action sans titre)", position: row[:position]
        ).recordable
      end

      def after_import_row(todo, row, _ref)
        heal_group(todo, row)
        name = row[:assignee_name].to_s.strip
        return if name.blank?
        member = member_from_identifier(name)
        if member&.user
          TodoAssignment.find_or_create_by!(todo: todo, user: member.user)
        else
          unresolved!(row, fk_column: "assignee_name", target_table: "members", target_legacy_id: name)
        end
      end

      # Un Todo issu de la table `tasks` (source native, assigné par FK) au même
      # titre normalisé dans le même projet — le jumeau qui rend l'action miroir.
      def mirror_task_todo(bucket, name)
        title = name.to_s.strip
        return nil if title.blank?
        Recording.where(bucket: bucket, recordable_type: "Todo")
          .where("LOWER(TRIM(title)) = ?", title.downcase)
          .find_each do |recording|
            ref = LegacyRef.where(new_type: "Todo", new_id: recording.recordable_id, legacy_table: "tasks").first
            return recording.recordable if ref
          end
        nil
      end

      # Recording parent du Todo : Todolist legacy, ou liste de repli du projet
      # porteur (training > pole_project > guild), ou liste de repli du HQ.
      def parent_list_recording(row)
        if row[:task_list_id].present?
          list = resolve!(row, fk_column: "task_list_id", legacy_table: "task_lists", legacy_id: row[:task_list_id])
          return list&.recording
        end

        project =
          if row[:training_id].present?
            resolve!(row, fk_column: "training_id", legacy_table: "academy_trainings", legacy_id: row[:training_id])
          elsif row[:pole_project_id].present?
            resolve!(row, fk_column: "pole_project_id", legacy_table: "pole_projects", legacy_id: row[:pole_project_id])
          elsif row[:guild_id].present?
            resolve!(row, fk_column: "guild_id", legacy_table: "guilds", legacy_id: row[:guild_id])
          else
            hq
          end
        return nil unless project

        fallback_list(project)
      end

      # Todolist « Actions importées » du projet — trouvée par titre sous le
      # todoset (idempotence au rejeu), créée au besoin. Mémoïsée par projet.
      def fallback_list(project)
        @fallback_lists[project.id] ||= begin
          todoset = tool_root!(project, "todoset")
          todoset.children.find_by(recordable_type: "Todolist", title: FALLBACK_LIST_TITLE) ||
            Recording.compose!(bucket: project, creator: creator, parent: todoset,
                               recordable: Todolist.new, title: FALLBACK_LIST_TITLE)
        end
      end

      def parent_group_name(row)
        return nil if row[:parent_id].blank?
        LegacyRef.for("actions", row[:parent_id])&.new_record&.recording&.title
      end

      # #649 — le groupe d'une liste, créé au besoin. Un titre vide n'en fait
      # pas naître : une action sans parent n'appartient à aucune phase.
      def group_container(list, name)
        return nil if name.blank?
        list.children.find_by(recordable_type: "TodoGroup", title: name) ||
          Recording.compose!(bucket: list.bucket, creator: creator, parent: list,
                             recordable: TodoGroup.new, title: name)
      end

      # Healing au REJEU : à la première passe, l'action parente n'était
      # peut-être pas encore importée — la tâche est alors née à plat sous sa
      # liste. Quand le parent arrive, on la range dans son groupe. C'est ce que
      # faisait l'enrichissement de `group_name`, en re-parentage.
      def heal_group(todo, row)
        recording = todo.recording
        return unless recording&.parent&.recordable_type == "Todolist"
        groupe = group_container(recording.parent, parent_group_name(row))
        recording.update!(parent: groupe) if groupe
      end
    end
  end
end
