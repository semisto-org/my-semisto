module Legacy
  module Conceptio
    # Phase 7b — `design/project_meeting` → `ScheduleEntry` (recordable).
    #
    # Une réunion de projet = une entrée du calendrier du projet design (parent =
    # racine de l'outil schedule, bucket = projet), comme ScheduleEntriesController.
    #
    # Colonnes legacy consommées :
    #   starts_at        → ScheduleEntry.starts_at (horodaté → all_day: false)
    #   duration_minutes → ScheduleEntry.ends_at = starts_at + durée (défaut 60 min)
    #   location         → ScheduleEntry.location
    #   title            → titre du Recording (fallback « Réunion »)
    #   project_id       → projet (via LegacyRef, FK requise)
    class ProjectMeetingImporter < BaseImporter
      def legacy_table = "design_project_meetings"
      def target_class = ScheduleEntry

      private

      # Enrichissables au rejeu (la prod fait foi si l'horaire a bougé).
      def attributes(row)
        { starts_at: to_time(row[:starts_at]), ends_at: ends_at(row), location: row[:location].presence }.compact
      end

      def build_record(_attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        schedule = tool_root(project, "schedule")
        Recording.compose!(
          bucket: project, creator: creator, parent: schedule,
          recordable: ScheduleEntry.new(
            starts_at: to_time(row[:starts_at]), ends_at: ends_at(row),
            location: row[:location].presence, all_day: false,
            **timestamp_attributes(row)
          ),
          title: row[:title].presence || "Réunion"
        ).recordable
      end

      def to_time(value) = value.presence&.to_time

      def ends_at(row)
        start = to_time(row[:starts_at])
        start && start + (row[:duration_minutes].presence || 60).to_i.minutes
      end
    end
  end
end
