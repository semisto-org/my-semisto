module Legacy
  module Academy
    # Phase 6b.4 — `academy/training_attendance` → `Attendance` (ligne de jointure).
    #
    # Une présence lie un Participant à une séance (ScheduleEntry). Elle porte le
    # BOUT de chaîne : ses deux FK visent des domaines Academy déjà importés, résolus
    # via LegacyRef. L'une non résolue → présence différée (loggée), réparée au rejeu.
    #
    #   academy_training_attendances.registration_id → Participant   (via LegacyRef)
    #   academy_training_attendances.session_id      → ScheduleEntry (via LegacyRef)
    #   academy_training_attendances.status          → present (bool : "present" → true)
    # HORS PÉRIMÈTRE : note (couche Academio, Phase 6b.2).
    #
    # Attendance N'EST PAS un recordable : on la construit directement (find_or_
    # initialize_by sur la paire unique participant×séance — double filet
    # d'idempotence, en plus du LegacyRef).
    class TrainingAttendanceImporter < BaseImporter
      def legacy_table = "academy_training_attendances"
      def target_class = Attendance

      private

      # {} → au rejeu, enrich ne touche rien (le booléen `present` est déjà posé ;
      # `false.blank?` étant vrai en Ruby, l'exclure évite une pseudo-réécriture).
      def attributes(_row) = {}

      def build_record(_attrs, row)
        participant = resolve!(row, fk_column: "registration_id", legacy_table: "academy_training_registrations", legacy_id: row[:registration_id])
        return nil unless participant

        entry = resolve!(row, fk_column: "session_id", legacy_table: "academy_training_sessions", legacy_id: row[:session_id])
        return nil unless entry

        attendance = Attendance.find_or_initialize_by(participant: participant, schedule_entry: entry)
        attendance.update!(present: present?(row))
        attendance
      end

      def present?(row) = row[:status].to_s == "present"
    end
  end
end
