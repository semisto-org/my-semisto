module Legacy
  module Academy
    # Phase 6b.4 — `academy/training_session` → `ScheduleEntry` (recordable).
    #
    # Une séance de formation = une entrée de calendrier rattachée au `schedule`
    # du projet academy (parent = racine de l'outil, bucket = projet), comme
    # ScheduleEntriesController.
    #
    # Colonnes legacy consommées :
    #   academy_training_sessions.start_date → starts_at (Date → datetime, all_day)
    #   academy_training_sessions.end_date   → ends_at
    #   academy_training_sessions.topic      → titre du Recording (fallback « Séance »)
    #   academy_training_sessions.photo_album_url → photo_album_url (fill-if-empty)
    #   academy_training_sessions.training_id → projet (via LegacyRef)
    # HORS PÉRIMÈTRE : trainer_ids, location_ids, meals/accommodation, packing_list…
    # (couche Academio + In Situ, Phase 6b.2). Les séances legacy sont datées à la
    # journée (pas d'heure fiable) → all_day: true.
    class TrainingSessionImporter < BaseImporter
      def legacy_table = "academy_training_sessions"
      def target_class = ScheduleEntry

      private

      # Enrichissables au rejeu (la prod fait foi si les dates ont bougé). Le titre
      # vit sur le Recording (pas le recordable) → non enrichi ici. L'album photos
      # (retour Michael 2026-07-11) suit la même règle fill-if-empty : `enrich` ne
      # remplit QUE le champ resté vide, jamais un album saisi par un formateur.
      def attributes(row)
        {
          starts_at: to_time(row[:start_date]), ends_at: to_time(row[:end_date]),
          photo_album_url: row[:photo_album_url].presence
        }.compact
      end

      def build_record(_attrs, row)
        project = resolve_project(row, row[:training_id])
        return nil unless project

        schedule = tool_root(project, "schedule")
        Recording.compose!(
          bucket: project, creator: creator, parent: schedule,
          recordable: ScheduleEntry.new(starts_at: to_time(row[:start_date]), ends_at: to_time(row[:end_date]),
                                        photo_album_url: row[:photo_album_url].presence, all_day: true),
          title: row[:topic].presence || "Séance"
        ).recordable
      end

      def to_time(value) = value.presence&.to_time
    end
  end
end
