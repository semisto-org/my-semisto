module Legacy
  module Academy
    # Phase 6b.2 — `academy/holiday` → `TrainingHoliday` (référentiel hub-scopé, PAS
    # un recordable). Comme TrainingLocation/TypeImporter : hérite directement de
    # Legacy::Importer (écriture via `target_class.new.save!`), injecte le hub cible
    # par les attributs, idempotent (LegacyRef) + fusion par DATE dans le hub.
    #
    # La table legacy était triviale (mono-lab) : une seule colonne utile, `date`
    # (unique). Pas de libellé dans l'ancienne app → `label` reste vide à l'import
    # (facultatif, saisi ensuite à la main pour la lisibilité du planning).
    #
    #   academy_holidays.date → TrainingHoliday.date
    class HolidayImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "academy_holidays"
      def target_class = TrainingHoliday

      private

      attr_reader :hub, :creator

      def attributes(row)
        { hub: hub, date: row[:date] }.compact
      end

      # Fusion par date dans le hub (le référentiel vivant fait foi) : rejeu, ou congé
      # déjà saisi à la main pour cette date → pas de doublon.
      def match_existing(row)
        return nil if row[:date].blank?
        hub.training_holidays.find_by(date: row[:date])
      end
    end
  end
end
