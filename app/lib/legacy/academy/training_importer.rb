module Legacy
  module Academy
    # Phase 6b.4 — `academy/training` → `Project` (kind: academy).
    #
    # Une formation de l'ancienne app = un projet-bucket dans le hub cible. C'est
    # la RACINE de la chaîne Academy : catégories, séances, inscriptions et
    # présences se rattachent toutes à ce projet (chaînage via LegacyRef).
    #
    # Project N'EST PAS un recordable (il EST le bucket) : on garde donc la branche
    # `target_class.new.save!` de Legacy::Importer (hub/creator/kind posés à la
    # création via create_only). On enrichit juste import_row pour installer, après
    # création, les outils que les sous-importeurs peuplent.
    #
    # Colonnes legacy consommées (le reste — description, status, price, vat_rate,
    # checklist… — relève de la couche Academio, Phase 6b.2, HORS PÉRIMÈTRE) :
    #   academy_trainings.title                → Project.name
    #   academy_trainings.training_type_id     → Project.training_type     (via LegacyRef)
    #   academy_trainings.training_location_id → Project.training_location (via LegacyRef)
    #   academy_trainings.access_contact_ids   → Project.access_contact_ids (via LegacyRef "contacts")
    #   academy_trainings.photo_album_url      → Project.photo_album_url (fill-if-empty)
    #
    # Les deux référentiels sont importés EN TÊTE de chaîne (AcademyImporter) : en run
    # complet ils résolvent toujours. FK non résolue (run partiel/désordonné) →
    # LegacyUnresolvedRef (jamais perdue) + différée : le projet se crée SANS le lien
    # (FK optionnelle, pas de crash), et le lien est RÉPARÉ au rejeu — `enrich` ne
    # remplit que le champ resté vide (healing, le propre de l'étrangleur).
    class TrainingImporter < Legacy::Importer
      # Outils du projet academy accueillant la chaîne : categories & participants
      # → participant_list ; séances → schedule.
      TOOLS = %w[participant_list schedule].freeze

      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "academy_trainings"
      def target_class = Project

      private

      attr_reader :hub, :creator

      # Enrichissable au rejeu (la prod vivante fait foi si le nom a changé). Le type
      # et le lieu sont résolués via LegacyRef : nil (absent OU non encore importé) →
      # `.compact` les retire, donc jamais écrasés par nil et réparables au rejeu.
      def attributes(row)
        {
          name: row[:title].presence,
          # Album Google Photos de la formation (retour Michael 2026-07-11). Vide →
          # `.compact` le retire ; au rejeu, `enrich` ne remplit QUE le champ resté
          # vide (jamais d'écrasement d'un album saisi par un formateur côté 2026).
          photo_album_url: row[:photo_album_url].presence,
          training_type: resolve_training_type(row),
          training_location: resolve_training_location(row),
          access_contact_ids: resolve_access_contacts(row)
        }.compact
      end

      # academy_training_type legacy → TrainingType (référentiel hub-scopé) via
      # LegacyRef. Absent → nil (aucun log) ; pas encore importé → nil + LegacyUnresolvedRef.
      def resolve_training_type(row)
        resolve!(row, fk_column: "training_type_id",
                      legacy_table: "academy_training_types", legacy_id: row[:training_type_id])
      end

      # academy_training_location legacy → TrainingLocation via LegacyRef (idem).
      def resolve_training_location(row)
        resolve!(row, fk_column: "training_location_id",
                      legacy_table: "academy_training_locations", legacy_id: row[:training_location_id])
      end

      # Accès My Semisto accordés (mandat Michael 2026-07-10, remise en place du legacy
      # `academy_trainings.access_contact_ids`). Le jsonb legacy est une liste d'IDs de
      # CONTACTS LEGACY : on les RÉSOUT vers les IDs de contacts 2026 via LegacyRef("contacts",
      # id) — JAMAIS les IDs bruts (ils diffèrent d'une base à l'autre). Contact pas encore
      # importé → différé (LegacyUnresolvedRef, une entrée par contact) + réparé au rejeu.
      # Vide/aucun résolu → nil : `.compact` le retire (défaut [] à la création, jamais
      # d'accès vivant écrasé) et enrich le remplit s'il est resté vide (heal-on-replay).
      def resolve_access_contacts(row)
        legacy_ids = legacy_contact_ids(row[:access_contact_ids])
        return nil if legacy_ids.empty?

        legacy_ids.filter_map do |legacy_id|
          if (ref = LegacyRef.for("contacts", legacy_id))
            ref.new_record.id
          else
            unresolved!(row, fk_column: "access_contact_ids[#{legacy_id}]",
                             target_table: "contacts", target_legacy_id: legacy_id)
            nil
          end
        end.uniq.presence
      end

      # jsonb legacy → liste d'IDs (tolère un Array déjà décodé OU une chaîne JSON brute
      # renvoyée par l'extraction `SELECT *`).
      def legacy_contact_ids(raw)
        list = raw.is_a?(String) ? (JSON.parse(raw) rescue []) : raw
        Array(list).map { |v| v.to_s.strip }.reject(&:blank?)
      end

      # Posés à la SEULE création : jamais réécrits par enrich.
      def create_only_attributes(_row) = { hub: hub, creator: creator, kind: "academy" }

      # Après création/rejeu du projet-bucket (base), installe ses outils via le hook
      # post-save. Idempotent : le guard `tools.exists?` évite tout doublon au rejeu.
      def after_import_row(project, _row, _ref)
        TOOLS.each do |kind|
          project.install_tool!(kind: kind, creator: creator) unless project.tools.exists?(kind: kind)
        end
      end
    end
  end
end
