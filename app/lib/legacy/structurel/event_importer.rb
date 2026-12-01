module Legacy
  module Structurel
    # Structurel — `event` (+ libellé `event_types` pré-joint) → `ScheduleEntry`.
    #
    # Le porteur legacy (projectable) est NULL sur les 500 lignes du snapshot →
    # tout va au calendrier du HQ (les réunions du collectif) ; le code résout
    # quand même un porteur présent (robustesse au delta d'ici au cutover).
    #
    # Colonnes legacy consommées :
    #   title             → titre du Recording
    #   start_date/end_date → starts_at / ends_at
    #   all_day           → all_day
    #   location          → location
    #   event_type_label (pré-joint) → ligne « Type » des notes riches — PAS de
    #                       champ catégorie sur ScheduleEntry (documenté) ; le
    #                       référentiel event_types n'est donc pas matérialisé
    #   description       → notes riches (paragraphes échappés)
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES (rapport de PR) : cycle_id (Shape-Up abandonné), notion_*
    # (panier Phase 11). event_attendees / event_action_items : 0 ligne au
    # snapshot (rien à mapper — mention).
    class EventImporter < BaseImporter
      def legacy_table = "events"
      def target_class = ScheduleEntry

      private

      def attributes(row)
        { starts_at: row[:start_date].presence, ends_at: row[:end_date].presence,
          location: row[:location].presence }.compact
      end

      def build_record(_attrs, row)
        project = porteur(row)
        return nil unless project

        schedule = tool_root!(project, "schedule")
        Recording.compose!(
          bucket: project, creator: creator, parent: schedule,
          recordable: ScheduleEntry.new(
            starts_at: row[:start_date], ends_at: row[:end_date],
            all_day: !!row[:all_day], location: row[:location].presence,
            notes: notes_html(row),
            **timestamp_attributes(row)
          ),
          title: row[:title].presence || "Événement"
        ).recordable
      end

      def porteur(row)
        return hq if row[:projectable_type].blank?
        resolve_porteur(row, type: row[:projectable_type], id: row[:projectable_id], fk_column: "projectable_id")
      end

      def notes_html(row)
        (Flatten.line("Type", row[:event_type_label]) + Flatten.paragraphs(row[:description])).presence
      end
    end
  end
end
